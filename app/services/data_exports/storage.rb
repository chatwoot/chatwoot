require 'active_storage/service/mirror_service'

module DataExports::Storage
  def self.private?(service)
    return !service.public? unless service.is_a?(ActiveStorage::Service::MirrorService)

    [service.primary, *service.mirrors].all? { |target| private?(target) }
  end

  # Fragments are read immediately by the assembler and discarded after publication. Asynchronous mirroring is for the final blob.
  def self.primary(service)
    service.is_a?(ActiveStorage::Service::MirrorService) ? primary(service.primary) : service
  end
end
