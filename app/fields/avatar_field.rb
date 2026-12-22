require 'administrate/field/base'

class AvatarField < Administrate::Field::Base
  def avatar_url
    return data.presence if data.presence

    resource.is_a?(User) ? '/assets/administrate/user/avatar.svg' : '/assets/administrate/bot/avatar.svg'
  end
end
