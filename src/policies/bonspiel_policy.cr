class BonspielPolicy < ApplicationPolicy(Bonspiel)
  def index?
    true
  end

  def show?
    u = user
    r = record
    return false if u.nil? || r.nil?
    r.owner_id == u.id
  end

  def create?
    !user.nil?
  end

  def update?
    u = user
    r = record
    return false if u.nil? || r.nil?
    r.owner_id == u.id
  end

  def delete?
    u = user
    r = record
    return false if u.nil? || r.nil?
    r.owner_id == u.id
  end
end
