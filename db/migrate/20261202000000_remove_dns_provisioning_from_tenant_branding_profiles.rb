# Tenant subdomains are served by a DNS-only wildcard record, so the app no longer creates DNS records.
class RemoveDnsProvisioningFromTenantBrandingProfiles < ActiveRecord::Migration[7.1]
  def change
    remove_index :tenant_branding_profiles, :provisioning_status
    remove_column :tenant_branding_profiles, :origin_ip, :string, null: false
    remove_column :tenant_branding_profiles, :provisioning_status, :string, default: 'pending', null: false
    remove_column :tenant_branding_profiles, :cloudflare_dns_record_id, :string
    remove_column :tenant_branding_profiles, :provisioning_error, :text
    remove_column :tenant_branding_profiles, :provisioned_at, :datetime
  end
end
