require 'rails_helper'

RSpec.describe PersianSearchPattern do
  describe '.build' do
    it 'treats Persian and Arabic yeh and kaf as interchangeable' do
      expect(described_class.build('یاس')).to eq('%_اس%')
      expect(described_class.build('کامران')).to eq('%_امران%')
      expect(described_class.build('می‌شود')).to eq('%م__شود%')
    end

    it 'treats Persian and Arabic digits as interchangeable' do
      expect(described_class.build('سفارش ۱۲۳')).to eq('%سفارش ___%')
    end

    it 'can build a prefix pattern for ranked starts-with matches' do
      expect(described_class.build('سلام', prefix: true)).to eq('سلام%')
    end

    it 'escapes SQL LIKE wildcards from user input' do
      expect(described_class.build('100%_done\\')).to eq('%100\\%\\_done\\\\%')
    end

    it 'trims surrounding whitespace' do
      expect(described_class.build('  یاس  ')).to eq('%_اس%')
    end
  end
end
