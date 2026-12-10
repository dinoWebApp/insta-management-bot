require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module InstaManagementBot
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # DB는 UTC 저장(Rails 기본), 화면·지표('오늘')는 한국 시간(DSH-001, PRD 11장)
    config.time_zone = "Seoul"
    # 화면 문구·오류 문구 한국어(PRD 12.5)
    config.i18n.default_locale = :ko

    # config.eager_load_paths << Rails.root.join("extras")

    # This app does not process images: Active Storage variants are disabled
    # and the image_processing gem is not bundled (see AGENTS.md).
    config.active_storage.variant_processor = :disabled
  end
end
