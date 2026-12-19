require 'rails_helper'

RSpec.describe DataExports::Conversations::Transcript do
  it 'preserves private notes and activities and strips deleted bodies and attachment metadata' do
    message = create(:message, :with_attachment, message_type: :outgoing, private: true, content: "a\nb")
    expect(described_class.record(message, 19)).to include(private: true, content: "a\nb", conversation_display_id: 19,
                                                           attachments: [{ name: 'avatar.png', type: 'image' }])
    message.assign_attributes(deleted: true, message_type: :activity, sender: nil)
    expect(described_class.record(message,
                                  19)).to include(message_type: 'activity', deleted: true, content: nil, details: {}, attachments: [], sender: nil)
  end

  it 'projects only display fields from structured messages' do
    message = build(:message, content_type: 'cards', content_attributes: { items: [{ title: 'Offer', storage_key: 'hidden' }], secret: 'hidden' })
    expect(described_class.details(message)).to eq('items' => [{ 'title' => 'Offer' }])
  end

  it 'keeps the stored CSAT rating and feedback without unrelated survey data' do
    message = build(:message, content_type: :input_csat, content_attributes: {
                      display_type: 'emoji', submitted_values: { csat_survey_response: { rating: 4, feedback_message: 'Thanks',
                                                                                         internal: 'discard' } }
                    })
    expect(described_class.details(message)).to eq('display_type' => 'emoji', 'submitted_values' => {
                                                     'csat_survey_response' => { 'rating' => 4, 'feedback_message' => 'Thanks' }
                                                   })
  end

  it 'keeps the original email body when inline images rendered it with private attachment links' do
    original = 'See [image: chart.png]'
    rendered = 'See <img src="https://support.example/rails/active_storage/blobs/redirect/signed-token/chart.png" alt="chart.png">'
    email = { subject: 'Chart', text_content: { reply: original, full: rendered, quoted: original }, headers: { 'internal' => 'hidden' } }
    message = build(:message, content_type: :incoming_email, content_attributes: { email: email })
    expect(described_class.details(message)).to eq('email' => { 'subject' => 'Chart', 'text_content' => {
                                                     'reply' => original, 'full' => original, 'quoted' => original
                                                   } })
  end

  it 'projects the display status for calls and redacts text tombstones like the existing message readers' do
    data = { status: 'completed', call_sid: 'internal', duration_seconds: 15, accepted_by: { id: 7, name: 'Pat' } }
    message = create(:message, content_type: 'voice_call', content_attributes: { data: data })
    expect(described_class.details(message)).to eq('data' => data.except(:call_sid).deep_stringify_keys)
    message.update!(deleted: 'true')
    expect(described_class.record(message.reload, 1)).to include(deleted: true, content: nil, details: {}, attachments: [])
  end

  it 'preserves untruncated plain text from an HTML-only email while omitting the rendered HTML' do
    full_reply = 'mail body ' * 20_000
    rendered = { reply: full_reply, quoted: 'Latest reply', full: '<img src="private-token">' }
    email = { html_content: rendered }
    message = build(:message, content_type: :incoming_email, content: full_reply.truncate(150_000), content_attributes: { email: email })
    expect(described_class.details(message)).to eq('email' => { 'html_content' => { 'reply' => full_reply, 'quoted' => 'Latest reply' } })
  end
end
