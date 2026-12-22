class SuperAdmin::TenantBrandingProfilesController < SuperAdmin::ApplicationController
  def destroy
    redirect_to super_admin_tenant_branding_profile_path(requested_resource),
                alert: I18n.t('super_admin.tenant_branding_profiles.disable_before_removal')
  end
end
