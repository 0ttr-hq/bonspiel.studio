class Draws::Show < BrowserAction
  get "/draws/:draw_id" do
    draw = DrawQuery.find(draw_id)
    bonspiel = draw.bonspiel!

    unless bonspiel.owner_id == current_user.id
      raise Lucky::RouteNotFoundError.new(context)
    end

    html ShowPage, draw: draw
  end
end
