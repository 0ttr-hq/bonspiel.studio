class Games::Presenting::Update < BrowserAction
  put "/games/:game_id/presenting" do
    game = GameQuery.find(game_id)
    bonspiel = game.bonspiel!

    unless bonspiel.owner_id == current_user.id
      raise Lucky::RouteNotFoundError.new(context)
    end

    SaveBonspiel.update(bonspiel, params) do |operation, _|
      html UpdatePage, operation: operation, draw: game.draw!
    end
  end
end
