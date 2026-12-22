require 'rails_helper'

RSpec.describe PersianSearchPattern do
  describe '.build' do
    it 'matches Persian and Arabic yeh and kaf with the same character classes' do
      expect(described_class.build('یاس')).to eq('[یيىئ][اأإآٱ]س')
      expect(described_class.build('کامران')).to eq('[کك][اأإآٱ]مر[اأإآٱ]ن')
      expect(described_class.build('می‌شود')).to eq("م[یيىئ][\\s\u200c]*ش[وؤ]د")
    end

    it 'keeps digit identity while allowing Persian, Arabic and Latin digits' do
      expect(described_class.build('۱۲۳')).to eq('[1۱١][2۲٢][3۳٣]')
      expect(described_class.build('123')).to eq('[1۱١][2۲٢][3۳٣]')
    end

    it 'does not turn digits or letters into a match-anything wildcard' do
      pattern = described_class.build('۱۲۳')
      expect(pattern).not_to include('___')
      expect(pattern.scan(/\[[^\]]+\]/).size).to eq(3)
    end

    it 'can build an anchored prefix pattern for ranked starts-with matches' do
      expect(described_class.build('سلام', prefix: true)).to eq('^سل[اأإآٱ]م')
    end

    it 'escapes regular-expression metacharacters from user input' do
      expect(described_class.build('a.b*c')).to eq('a\\.b\\*c')
    end

    it 'trims surrounding whitespace' do
      expect(described_class.build('  یاس  ')).to eq('[یيىئ][اأإآٱ]س')
    end
  end
end
