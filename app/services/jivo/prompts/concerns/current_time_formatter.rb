module Jivo::Prompts::Concerns::CurrentTimeFormatter
  private

  # The model has no clock, so every reply prompt states the current date and time in the
  # time zone resolved for the conversation (state[:time_zone]). It changes every minute, so
  # prompts render it near the end, after the fixed text OpenAI can cache.
  def current_time_section
    zone = ActiveSupport::TimeZone[state_time_zone] || ActiveSupport::TimeZone['UTC']
    now = Time.current.in_time_zone(zone)

    <<~SECTION
      [Current Date and Time]
      It is now #{now.strftime('%A, %-d %B %Y, %H:%M')} (#{zone.tzinfo.name}, UTC#{now.formatted_offset}). Use this for anything that depends on today's date, the time of day or how many days are left. Never guess the date.
    SECTION
  end

  def state_time_zone
    (state.is_a?(Hash) && state[:time_zone]).presence || 'UTC'
  end
end
