class RequestSignUpConfirmation < Avram::Operation
  include UserFromEmail

  attribute email : String

  def run
    user = user_from_email
    validate(user)

    user if valid?
  end

  def validate(user : User?)
    validate_required email
  end
end
