# The markdown the reply editor keeps on each channel and in a private note; it
# strips everything else when a suggestion is accepted. Mirrors FORMATTING in
# app/javascript/dashboard/constants/editor.js. nil is a plain text channel.
module Captain::ChannelFormatting
  FORMATS = {
    'Channel::Email' => 'bold, italic, inline code, links, bulleted lists, numbered lists, code blocks, block quotes, tables',
    'Channel::WebWidget' => 'bold, italic, inline code, links, strikethrough, bulleted lists, numbered lists, code blocks, block quotes',
    'Channel::Api' => 'bold, italic',
    'Channel::FacebookPage' => 'bold, italic, inline code, strikethrough, bulleted lists, numbered lists, code blocks',
    'Channel::Whatsapp' => 'bold, italic, inline code, strikethrough, bulleted lists, numbered lists, code blocks',
    'Channel::Instagram' => 'bold, italic, inline code, strikethrough, bulleted lists, numbered lists',
    'Channel::Line' => 'bold, italic, inline code, strikethrough, code blocks',
    'Channel::Telegram' => 'bold, italic, inline code, links',
    'Channel::TwitterProfile' => nil,
    'Channel::TwilioSms' => nil,
    'Channel::Sms' => nil,
    'Channel::Tiktok' => nil,
    'Context::PrivateNote' => 'bold, italic, inline code, links, strikethrough, bulleted lists, numbered lists, code blocks, block quotes'
  }.freeze

  def self.rule_for(inbox, private_note: false)
    return if inbox.nil?

    channel_type = inbox.twilio_whatsapp? ? 'Channel::Whatsapp' : inbox.channel_type
    formats = FORMATS.fetch(private_note ? 'Context::PrivateNote' : channel_type)
    return 'Write plain text without markdown. This channel cannot send any formatting.' if formats.nil?

    "Format with only #{formats}. This channel cannot send headings or any other markdown, so write a section title as a bold line."
  end
end
