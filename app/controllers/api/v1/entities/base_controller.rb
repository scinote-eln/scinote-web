# frozen_string_literal: true

module Api
  module V1
    module Entities
      # Flat, read-only endpoints that list entities across all teams of the current user,
      # without the need to traverse the nested team/project/experiment hierarchy.
      # Records are serialized with the regular API serializers and include a self link
      # pointing to the regular (nested) API endpoint.
      class BaseController < Api::V1::BaseController
        SORTABLE_FIELDS = %w(created_at updated_at).freeze
        DEFAULT_SORT = '-updated_at'
        ISO8601_DATE_REGEX = /\A\d{4}-\d{2}-\d{2}\z/

        def index
          records = sort_records(apply_filters(base_scope))
                    .page(params.dig(:page, :number))
                    .per(params.dig(:page, :size))

          render jsonapi: records, each_serializer: serializer, **serializer_options
        end

        def show
          record = find_by_prefixed_id(base_scope, params.require(:id))

          render jsonapi: record, serializer: serializer, **serializer_options
        end

        private

        def base_scope
          @base_scope ||= readable_records
        end

        # Relation of all records readable by the current user, across their teams
        def readable_records
          raise NotImplementedError
        end

        def apply_filters(records)
          records
        end

        def serializer
          raise NotImplementedError
        end

        def serializer_options
          {
            scope: { metadata: params['with-metadata'] == 'true' },
            include: include_params,
            entity_links: true
          }
        end

        def teams
          @teams ||= begin
            user_teams = current_user.teams
            team_ids = params.dig(:filter, :team_id)
            user_teams = user_teams.where(id: parse_id_list(Team, team_ids)) if team_ids.present?
            user_teams.to_a
          end
        end

        def readable_teams
          @readable_teams ||= teams.select do |team|
            current_user.permission_team = team
            can_read_team?(team)
          end
        end

        # Builds a relation of records readable in any of the readable teams, with a single permission scope.
        # Only for models whose user assignments always belong to the record's own team.
        def readable_in_teams(klass)
          return klass.none if readable_teams.empty?

          klass.where(id: yield(readable_teams).select(:id))
        end

        # Builds a relation of records, each of them scoped by permissions in the context of its own team.
        # Slower than readable_in_teams, for models that can be shared with other teams.
        def team_scoped(klass)
          scopes = readable_teams.map { |team| klass.where(id: yield(team).select(:id)) }

          scopes.reduce(:or) || klass.none
        end

        def find_by_prefixed_id(records, value)
          id = parse_prefixed_id(records.model, value)
          raise ActiveRecord::RecordNotFound.new(nil, records.model.name, :id, value) if id.nil?

          records.find(id)
        end

        # Accepts either a numeric ID (e.g. 123), or a prefixed ID (e.g. TA123)
        def parse_prefixed_id(klass, value)
          value = value.to_s.strip
          prefix = klass.const_defined?(:ID_PREFIX) ? klass::ID_PREFIX : nil
          value = value[prefix.length..] if prefix && value.upcase.start_with?(prefix)
          value.match?(/\A\d+\z/) ? value.to_i : nil
        end

        # Comma separated list of numeric or prefixed IDs
        def parse_id_list(klass, value)
          value.to_s.split(',').map do |id|
            parse_prefixed_id(klass, id) || raise(FilterParamError)
          end
        end

        # Matches either the name or the prefixed ID (code) of the record
        def query_filter(records)
          return records if params.dig(:filter, :query).blank?

          records.where_attributes_like(
            ["#{records.table_name}.name", records.model::PREFIXED_ID_SQL],
            params.dig(:filter, :query)
          )
        end

        # Overrides the base filter, which only parses dates, to also support ISO 8601 date-times
        def timestamps_filter(records)
          %i(created_at updated_at).each do |field|
            from = parse_timestamp(params.dig(:filter, field, :from))
            to = parse_timestamp(params.dig(:filter, field, :to), end_of_day: true)
            next unless from || to

            records = records.where(field => (from..to))
          end
          records
        end

        # ISO 8601 date (2026-11-30) or date-time (2026-11-30T10:00:00Z), date-times without offset are treated as UTC.
        # Date-only upper bounds are inclusive (the whole day is matched).
        def parse_timestamp(value, end_of_day: false)
          return if value.blank?

          if value.match?(ISO8601_DATE_REGEX)
            date = Date.iso8601(value).in_time_zone('UTC')
            end_of_day ? date.end_of_day : date
          else
            ActiveSupport::TimeZone['UTC'].iso8601(value)
          end
        rescue ArgumentError
          raise FilterParamError
        end

        def time_trackable_status_filter(records)
          return records if params.dig(:filter, :status).blank?

          statuses = params.dig(:filter, :status).to_s.split(',').map(&:strip)
          raise FilterParamError if (statuses - TimeTrackable::STATUS_ORDER.map(&:to_s)).any?

          statuses.map { |status| records.public_send(status) }.reduce(:or)
        end

        def archived_param
          case params.dig(:filter, :archived)
          when nil, '' then nil
          when 'true' then true
          when 'false' then false
          else raise FilterParamError
          end
        end

        # sort=created_at,-updated_at
        def sort_records(records)
          sort_fields = (params[:sort].presence || DEFAULT_SORT).to_s.split(',').map(&:strip)

          order = sort_fields.to_h do |field|
            direction = field.start_with?('-') ? :desc : :asc
            field = field.delete_prefix('-')
            unless SORTABLE_FIELDS.include?(field)
              raise ActionController::BadRequest,
                    I18n.t('api.core.errors.sort_parameter.detail', field: field, fields: SORTABLE_FIELDS.join(', '))
            end

            [field.to_sym, direction]
          end

          records.order(order).order(id: :desc)
        end
      end
    end
  end
end
