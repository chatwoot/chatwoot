require 'rails_helper'

describe BidiText do
  describe '.direction' do
    {
      'Persian' => 'سلام، وقت بخیر!',
      'Hebrew' => 'שלום, מה שלומך?',
      'a Latin first word' => 'iPhone 15 Pro در انبار موجود است (رنگ Black).',
      'code before the text' => "```bash\nnpm install --save chatwoot --verbose\n```\nاین دستور را اجرا کنید"
    }.each do |name, text|
      it "is rtl for #{name}" do
        expect(described_class.direction(text)).to eq('rtl')
      end
    end

    {
      'English' => 'Hello! How can I help you today?',
      'English with a Persian name' => 'Please call گودرز جعفری tomorrow morning',
      'English words joined by &nbsp;' => "Please\u00a0call\u00a0now سلام",
      'a Persian phone number' => '۰۲۱ ۱۲۳۴ ۵۶۷۸',
      'Persian digits after a word' => 'Phone:۰۲۱ call now!',
      'Arabic digits after a word' => 'Phone:٠٢١ call now!'
    }.each do |name, text|
      it "is ltr for #{name}" do
        expect(described_class.direction(text)).to eq('ltr')
      end
    end

    it 'is nil without letters or digits' do
      expect(described_class.direction('!؟')).to be_nil
      expect(described_class.direction(nil)).to be_nil
    end

    it 'decides by the beginning of a long text' do
      expect(described_class.direction(('Hello there. ' * 100) + ('سلام ' * 1000))).to eq('ltr')
    end
  end

  describe '.persian_digits?' do
    it 'tells Persian from Arabic and English' do
      expect(described_class.persian_digits?('مراحل را انجام دهید')).to be(true)
      expect(described_class.persian_digits?('افتح الإعدادات')).to be(false)
      expect(described_class.persian_digits?('Please call گودرز جعفری tomorrow morning')).to be(false)
      expect(described_class.persian_digits?(nil)).to be(false)
    end
  end

  describe 'NUMBER_GROUP' do
    {
      'شماره من ۰۲۱-۸۸۷۷۶۶۵۵ است' => ['۰۲۱-۸۸۷۷۶۶۵۵'],
      'رقمي ٠٢١-٨٨٧٧٦٦٥٥' => ['٠٢١-٨٨٧٧٦٦٥٥'],
      'تلفن:(021) 88776655' => ['(021) 88776655'],
      'تلفن (۰۲۱)۸۸۷۷۶۶۵۵ یا (415) 555-2671' => ['(۰۲۱)۸۸۷۷۶۶۵۵', '(415) 555-2671'],
      'تلفن 415 555-2671 یا ۹۱۲ ۳۴۵ ۶۷۸۹' => ['415 555-2671', '۹۱۲ ۳۴۵ ۶۷۸۹'],
      'تلفن 1 415 555 2671 یا 1 (415) 555-2671' => ['1 415 555 2671', '1 (415) 555-2671'],
      "تلفن +1\u00a0415\u00a0555\u00a02671 یا (021)\u00a08877\u202f6655 یا 021\u201188776655" =>
        ["+1\u00a0415\u00a0555\u00a02671", "(021)\u00a08877\u202f6655", "021\u201188776655"],
      'با +98(21)88776655 یا +1 (415) 555-2671 تماس' => ['+98(21)88776655', '+1 (415) 555-2671'],
      '(تلفن 021-88776655) یا 021-44332211 (10 خط)' => %w[021-88776655 021-44332211],
      '(12) 09121234567 و (۱۰۱) ۰۹۱۲۱۲۳۴۵۶۷' => [],
      'با +98 21 8877 6655 یا +982188776655 تماس' => ['+98 21 8877 6655', '+982188776655'],
      '021-88776655 1403-05-12' => %w[021-88776655 1403-05-12],
      'کارت 6037 9912 3456 7890، کد پستی ۱۲۳۴۵-۶۷۸۹۰' => ['6037 9912 3456 7890', '۱۲۳۴۵-۶۷۸۹۰'],
      'دمای -5 تا +۴۰.۵ درجه' => ['-5', '+۴۰.۵'],
      'قیمت 1,250,000 در ۱۴۰۳/۰۵/۱۲ ساعت 14:30، ۳-۵ روز، مراحل 1-2-3' => [],
      'سفارش ORD-2024-08-0002 در https://example.com/021-88776655 و کالا-5' => []
    }.each do |text, numbers|
      it "finds #{numbers.inspect} in #{text}" do
        expect(text.scan(described_class::NUMBER_GROUP)).to eq(numbers)
      end
    end
  end
end
