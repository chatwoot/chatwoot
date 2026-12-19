require 'rails_helper'

describe MessageFormatHelper do
  describe '#transform_user_mention_content' do
    context 'when transform_user_mention_content called' do
      it 'return transformed text correctly' do
        expect(helper.transform_user_mention_content('[@john](mention://user/1/John%20K), check this ticket')).to eq '@john, check this ticket'
      end

      it 'handles emoji in display names correctly' do
        content = '[@👍 customer support](mention://team/1/%F0%9F%91%8D%20customer%20support), please help'
        expected = '@👍 customer support, please help'
        expect(helper.transform_user_mention_content(content)).to eq expected
      end

      it 'handles multiple mentions with emojis and spaces' do
        content = 'Hey [@John Doe](mention://user/1/John%20Doe) and [@🚀 Dev Team](mention://team/2/%F0%9F%9A%80%20Dev%20Team)'
        expected = 'Hey @John Doe and @🚀 Dev Team'
        expect(helper.transform_user_mention_content(content)).to eq expected
      end

      it 'handles emoji-only team names' do
        expect(helper.transform_user_mention_content('[@🔥](mention://team/3/%F0%9F%94%A5) urgent')).to eq '@🔥 urgent'
      end

      it 'handles special characters in names' do
        expect(helper.transform_user_mention_content('[@user@domain.com](mention://user/4/user%40domain.com) check')).to eq '@user@domain.com check'
      end

      it 'returns empty string for nil content' do
        expect(helper.transform_user_mention_content(nil)).to eq ''
      end

      it 'returns empty string for empty content' do
        expect(helper.transform_user_mention_content('')).to eq ''
      end
    end
  end

  describe '#render_notification_content' do
    it 'renders the plain text of the message' do
      content = "Hi *there*, [@john](mention://user/1/John%20K)\n\nsecond paragraph"
      expect(helper.render_notification_content(content)).to eq "<p>Hi there, @john</p>\n\n<p>second paragraph</p>"
    end

    it 'escapes HTML in the plain text' do
      expect(helper.render_notification_content('a &lt;b&gt;bold&lt;/b&gt; word')).to eq '<p>a &lt;b&gt;bold&lt;/b&gt; word</p>'
    end

    it 'does not turn escaped Markdown into links or images' do
      content = '\\[docs\\]\\(https://example.com\\) \\!\\[\\]\\(https://example.com/p.png\\)'
      expect(helper.render_notification_content(content)).to eq '<p>[docs](https://example.com) ![](https://example.com/p.png)</p>'
    end

    it 'does not break long lines' do
      content = "#{'word ' * 40}end\nsame paragraph"
      expect(helper.render_notification_content(content)).to eq "<p>#{'word ' * 40}end same paragraph</p>"
    end

    it 'returns an empty string for blank content' do
      expect(helper.render_notification_content(nil)).to eq ''
    end
  end
end
