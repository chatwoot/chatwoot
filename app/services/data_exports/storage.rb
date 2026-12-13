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

  def self.delete_prefix!(service, prefix)
    service.delete_prefixed(prefix)
    verify_s3_deletion!(service, prefix)
  end

  def self.verify_s3_deletion!(service, prefix)
    if service.is_a?(ActiveStorage::Service::MirrorService)
      [service.primary, *service.mirrors].each { |target| verify_s3_deletion!(target, prefix) }
    elsif defined?(ActiveStorage::Service::S3Service) && service.is_a?(ActiveStorage::Service::S3Service)
      # Active Storage's S3 bulk delete can return normally with individual object errors.
      raise IOError, 'S3 still contains staged export files after deletion.' if service.bucket.objects(prefix: prefix, max_keys: 1).first
    end
  end
  private_class_method :verify_s3_deletion!
end
