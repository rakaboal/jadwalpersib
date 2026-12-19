# Normalisasi status FotMob sebelum dikirim ke browser.
module MatchStatus
  module_function

  def unavailable?(fixture)
    status = fixture["status"] || {}
    %w[cancelled canceled postponed abandoned].any? { |key| status[key] == true } ||
      [status["reason"], status["liveTime"]].any? { |v| v.to_s.match?(/cancelled|canceled|postponed|abandoned|\bPST\b/i) }
  end

  def featured(fixtures, overview)
    available = fixtures.reject { |f| unavailable?(f) || f.dig("status", "finished") }
    live = available.find { |f| f.dig("status", "started") }
    return live if live

    # Daftar pertandingan bisa lebih baru dari overview setelah FT atau penundaan.
    if overview && !unavailable?(overview) && !overview.dig("status", "finished")
      listed = fixtures.find { |f| f["id"] && f["id"].to_s == overview["id"].to_s }
      return overview unless listed
      return listed if available.include?(listed)
    end
    available.select { |f| f.dig("status", "utcTime") }.min_by { |f| f.dig("status", "utcTime") } || {}
  end

  def score(fixture)
    text = fixture.dig("status", "scoreStr").to_s.strip
    return text if text.match?(/\d+\s*[-:]\s*\d+/)
    goals = %w[home away].map { |side| fixture.dig(side, "score").to_s.strip }
    goals.join(" - ") if goals.all? { |g| g.match?(/\A\d+\z/) }
  end

  def halftime?(status)
    status["started"] == true && !status["finished"] &&
      (status.dig("liveTime", "short").to_s.strip.match?(/\AHT\z/i) ||
       status.dig("liveTime", "long").to_s.match?(/half[ -]*time/i))
  end
end
