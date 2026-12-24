class Draw < BaseModel
  table do
    column start_at : Time
    belongs_to bonspiel : Bonspiel

    has_many games : Game
  end

  def games!
    return previous_def.sort_by(&.sheet) unless previous_def.empty?

    bonspiel!.sheets.times.map do |n|
      SaveGame.upsert!(
        sheet: n.to_i16 + 1,
        draw_id: self.id,
        team_a_score: 0_i16,
        team_b_score: 0_i16,
        team_a_name: "Team A",
        team_b_name: "Team B",
        team_a_hammer: true,
        current_end: 0_i16,
        final: false
      )
    end.to_a
  end

  def to_s
    start_at.in(Time::Location.load("America/Chicago")).to_s("%a %b %-d %H:%M %P")
  end

  memoize def previous : Draw?
    DrawQuery.new
      .bonspiel_id(bonspiel_id)
      .start_at.lt(start_at)
      .start_at.desc_order
      .first?
  end

  memoize def next : Draw?
    DrawQuery.new
      .bonspiel_id(bonspiel_id)
      .start_at.gt(start_at)
      .start_at.asc_order
      .first?
  end
end
