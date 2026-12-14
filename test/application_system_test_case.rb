require "test_helper"

# Chrome 158+ rejects the "*" origin that Capybara 3.40.0 passes to
# Storage.clearDataForOrigin in ChromeDriver#reset!, so every system test
# errors with "invalid argument: * is not a valid URL". This backports the
# upstream fix (teamcapybara/capybara#2865): fall back to clearing all cookies
# plus local storage of the page being reset. Remove once Capybara > 3.40.0.
if Gem::Version.new(Capybara::VERSION) <= Gem::Version.new("3.40.0")
  require "capybara/selenium/driver"
  require "capybara/selenium/driver_specializations/chrome_driver"

  module ChromeDriverWildcardOriginFix
    def reset!
      url = current_url rescue nil
      @origin_before_reset = (URI(url).then { |u| "#{u.scheme}://#{u.host}:#{u.port}" } if url&.start_with?("http"))
      super
    ensure
      @origin_before_reset = nil
    end

    private

    def execute_cdp(cmd, params = {})
      super
    rescue Selenium::WebDriver::Error::InvalidArgumentError
      raise unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

      super("Network.clearBrowserCookies")
      if @origin_before_reset && params[:storageTypes].to_s.include?("local_storage")
        super("Storage.clearDataForOrigin", origin: @origin_before_reset, storageTypes: "local_storage")
      end
    end
  end
  Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeDriverWildcardOriginFix)
end

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # Use a shorter timeout but not too short
  Capybara.default_max_wait_time = 10

  # Increase the server timeout
  Capybara.register_server :puma do |app, port, host|
    require "rack/handler/puma"
    Rack::Handler::Puma.run(app, Host: host, Port: port, Threads: "0:1", Silent: true)
  end

  driven_by :selenium, using: :headless_chrome do |options|
    # Chrome settings for running in Docker
    options.add_argument("--headless=new")
    options.add_argument("--no-sandbox")  # Required for Docker
    options.add_argument("--disable-dev-shm-usage")  # Required for Docker
    options.add_argument("--disable-gpu")
    options.add_argument("--window-size=1400,1400")

    # Additional Docker-specific settings
    options.add_argument("--remote-debugging-port=9222")
    options.add_argument("--disable-site-isolation-trials")
  end

  # Helper method for debugging
  def debug_page
    save_and_open_screenshot
    save_page
  end

  def sign_in_as(user)
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: "password"
    click_on "Sign in"

    assert_text "Sign out"
  end
end
