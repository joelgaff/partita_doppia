json.user  { json.extract! @user, :id, :name, :email_address }
json.token { json.extract! @token, :id, :name, :scope, :created_at }
