class Games::Update < BrowserAction
  put "/games/:game_id" do
    game = GameQuery.find(game_id)
    bonspiel = game.draw!.bonspiel!

    unless bonspiel.owner_id == current_user.id
      raise Lucky::RouteNotFoundError.new(context)
    end

    SaveGame.update(game, params) do |operation, updated_game|
      html UpdatePage, operation: operation, game: updated_game
    end
  end
end
