require 'rails_helper'

describe BidiHelper do
  describe '#html_dir_attribute' do
    it 'is rtl for RTL languages, with or without a region' do
      expect(helper.html_dir_attribute('fa')).to eq('rtl')
      expect(helper.html_dir_attribute(:ar)).to eq('rtl')
      expect(helper.html_dir_attribute('ur_IN')).to eq('rtl')
    end

    it 'is ltr for the other languages' do
      expect(helper.html_dir_attribute('en')).to eq('ltr')
      expect(helper.html_dir_attribute('pt_BR')).to eq('ltr')
      expect(helper.html_dir_attribute(nil)).to eq('ltr')
    end
  end

  describe '#text_direction' do
    it 'follows the text' do
      expect(helper.text_direction('iPhone 15 در انبار موجود است!')).to eq('rtl')
      expect(helper.text_direction('Getting started (v2)')).to eq('ltr')
      expect(helper.text_direction('')).to eq('auto')
    end
  end

  describe '#bidi_tag' do
    it 'renders the text in its own direction, with numbers in reading order and the rest escaped' do
      html = helper.bidi_tag(:h3, '<b>تلفن</b> 021-88776655 یا 1403-05-12', class: 'text-lg')

      expect(html).to eq(
        '<h3 dir="rtl" class="text-lg">&lt;b&gt;تلفن&lt;/b&gt; <bdo dir="ltr">021-88776655</bdo> یا <bdo dir="ltr">1403-05-12</bdo></h3>'
      )
    end

    it 'does not change LTR text' do
      expect(helper.bidi_tag(:span, 'Call 021-88776655')).to eq('<span dir="ltr">Call 021-88776655</span>')
      expect(helper.bidi_tag(:span, nil)).to eq('<span dir="auto"></span>')
    end
  end
end
