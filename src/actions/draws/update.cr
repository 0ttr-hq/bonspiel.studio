class Draws::Update < BrowserAction
  put "/draws/:id" do
    draw = DrawQuery.find(id)
    bonspiel = draw.bonspiel!

    unless bonspiel.owner_id == current_user.id
      raise Lucky::RouteNotFoundError.new(context)
    end

    SaveDraw.update(draw, params) do |_, updated_draw|
      html UpdatePage, draw: updated_draw
    end
  end
end
