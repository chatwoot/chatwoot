class DataExports::Staging
  FILES = { conversations: 'conversations.csv', messages: 'messages.jsonl' }.freeze

  def self.purge_export!(export_id)
    ActiveStorage::Blob.service.delete_prefixed("data-export-staging/#{export_id}/")
  end

  def initialize(export, run_id)
    @run_prefix = "data-export-staging/#{export.id}/#{run_id}/"
    @service = ActiveStorage::Blob.service
  end

  def new_prefix(batch)
    "#{@run_prefix}#{batch.group_position}/#{batch.page_position}/#{SecureRandom.uuid}/"
  end

  def upload(prefix, kind, io)
    raise ArgumentError, 'Exports require private storage.' unless DataExports::Storage.private?(@service)

    io.rewind
    DataExports::Storage.primary(@service).upload(prefix + FILES.fetch(kind), io)
  end

  def download(prefix, kind, &)
    @service.download(prefix + FILES.fetch(kind), &)
  end

  def discard(prefix)
    @service.delete_prefixed(prefix)
  end

  def purge_run!
    @service.delete_prefixed(@run_prefix)
  end
end
