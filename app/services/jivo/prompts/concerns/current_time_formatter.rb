module Jivo::Prompts::Concerns::CurrentTimeFormatter
  # A travel date without a year that fell in this many past days is asked about (most likely a
  # slip); any older one means the next time that day comes round.
  RECENTLY_PASSED_DAYS = 60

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
      #{date_lookup(now.to_date)}
    SECTION
  end

  # The model cannot reliably work out on its own whether "5 September" is past or coming,
  # so the answer is spelled out (2026-12-26: replaces the "Live Date Check" HTTP tool).
  def date_lookup(today)
    first_passed = today - RECENTLY_PASSED_DAYS

    <<~LOOKUP.strip
      Date lookup for travel dates (flights, tours, holidays, hotels, new visas). Use it, do not work dates out yourself:
      - PASSED: #{full_date(first_passed)} to #{full_date(today - 1)}, with or without the year, and any date written with a year before today. Ask if they mean the same day one year later.
      - COMING, never say these are in the past. A date without a year means: #{coming_ranges(today, first_passed)}.
      Not for things that already happened, such as an expired visa or a date of birth: never question those dates.
    LOOKUP
  end

  # Dates from today up to the day before the PASSED window, in the next year they occur.
  def coming_ranges(today, first_passed)
    last_coming = first_passed - 1 + 1.year
    return "#{day_month(today)} to #{day_month(last_coming)} = #{today.year}" if last_coming.year == today.year

    "#{day_month(today)} to 31 December = #{today.year}; 1 January to #{day_month(last_coming)} = #{last_coming.year}"
  end

  def full_date(date) = date.strftime('%-d %B %Y')

  def day_month(date) = date.strftime('%-d %B')

  def state_time_zone
    (state.is_a?(Hash) && state[:time_zone]).presence || 'UTC'
  end
end
