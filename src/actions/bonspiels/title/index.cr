class Bonspiels::Title::Index < BrowserAction
  include Auth::AllowGuests

  get "/bonspiels/:bonspiel_id/title" do
    bonspiel = BonspielQuery.find(bonspiel_id)

    html IndexPage, bonspiel_name: bonspiel.name
  end
end
