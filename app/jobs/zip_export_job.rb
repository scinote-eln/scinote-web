# frozen_string_literal: true

require 'tmpdir'

class ZipExportJob < ApplicationJob
  include FailedDeliveryNotifiableJob

  def perform(user_id:, params: {}, file_type: :csv)
    @user = User.find(user_id)
    @file_type = file_type.to_sym
    I18n.backend.date_format = @user.settings[:date_format] || Constants::DEFAULT_DATE_FORMAT
    export_name = zip_name
    zip_input_dir = Dir.mktmpdir('temp_zip_', FileUtils.mkdir_p(Rails.root.join('tmp').to_s).first)
    zip_dir = FileUtils.mkdir_p(Rails.root.join('tmp/zip-ready').to_s).first
    full_zip_name = File.join(zip_dir, "#{SecureRandom.hex(8)}_#{export_name}")
    @zip_export = ZipExport.create!(user: @user)
    fill_content(zip_input_dir, params)
    @zip_export.zip!(zip_input_dir, full_zip_name)
    @zip_export.zip_file.attach(io: File.open(full_zip_name), filename: export_name)
    generate_notification!
  rescue Errno::ENOENT => e
    Rails.logger.error(e.message)
  ensure
    FileUtils.rm_rf([zip_input_dir, full_zip_name].compact, secure: true)
    I18n.backend.date_format = nil
  end

  private

  def zip_name
    "export_#{Time.now.utc.strftime('%F %H-%M-%S_UTC')}.zip"
  end

  def fill_content(dir, params)
    raise NotImplementedError
  end

  def generate_notification!
    DeliveryNotification.send_notifications(
      {
        title: I18n.t('zip_export.notification_title'),
        message: "<a data-id='#{@zip_export.id}' " \
                  "data-turbolinks='false' " \
                  "href='#{Rails.application
                                .routes
                                .url_helpers
                                .zip_exports_download_path(@zip_export)}'>" \
                  "#{@zip_export.zip_file_name}</a>",
        user_id: @user.id
      }
    )
  end
end
