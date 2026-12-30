# Active Storage reads this stream for its checksum and the final upload. Keep the attempt live during both passes.
class DataExports::Conversations::UploadStream
  delegate :size, :rewind, :pos, :seek, :eof?, to: :@file

  def initialize(file, &progress)
    @file = file
    @progress = progress
  end

  def read(...)
    @progress.call
    @file.read(...)
  end
end
