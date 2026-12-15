require 'rails_helper'

RSpec.describe Captain::Copilot::LinkCheck do
  let(:check) { described_class.new(['{"url":"https://help.example.com/hc/docs/articles/refunds"}'], run_id: 1) }

  it 'removes an unknown bare URL and keeps a known one' do
    draft = 'Share https://help.example.com/hc/docs/articles/refunds. The old page was https://example.com/refunds.'

    expect(check.strip(draft)).to eq('Share https://help.example.com/hc/docs/articles/refunds. The old page was .')
  end

  it 'removes a link that only the start of a known link matches, such as another conversation' do
    check = described_class.new(['[#123](/app/accounts/7/conversations/123)'], run_id: 1)

    expect(check.strip('See [#12](/app/accounts/7/conversations/12) and [#123](/app/accounts/7/conversations/123).'))
      .to eq('See #12 and [#123](/app/accounts/7/conversations/123).')
  end

  it 'removes a link to a word the instructions contain, and keeps a conversation link a tool returned' do
    check = described_class.new(['Never invent a URL. A list of values (null for no value).',
                                 '[#5](/app/accounts/7/conversations/5)'], run_id: 1)

    expect(check.strip('See [1](URL), [2](null) and [#5](/app/accounts/7/conversations/5).'))
      .to eq('See 1, 2 and [#5](/app/accounts/7/conversations/5).')
  end

  it 'keeps a known URL with an upper-case scheme' do
    check = described_class.new(['Docs: HTTPS://support.example.com/Docs'], run_id: 1)

    expect(check.strip('Go to HTTPS://support.example.com/Docs.')).to eq('Go to HTTPS://support.example.com/Docs.')
  end

  it 'keeps a reference link whose first definition is known' do
    draft = "See [guide][ref].\n\n[ref]: https://help.example.com/hc/docs/articles/refunds\n[ref]: https://example.com/p\n"

    expect(check.strip(draft)).to eq("See [guide][ref].\n\n[ref]: https://help.example.com/hc/docs/articles/refunds\n")
  end

  it 'keeps reference syntax inside code' do
    draft = "```\n[guide][ref]\n\n[ref]: page.html\n```\n"

    expect(check.strip(draft)).to eq(draft)
  end

  it 'keeps a chart marker written as a link, so its chart is still attached' do
    expect(check.strip('Monthly volume: [copilot-chart:12](https://example.com/chart)')).to eq('Monthly volume: [copilot-chart:12]')
  end

  describe 'link forms' do
    let(:check) do
      described_class.new(['{"url":"https://help.example.com/hc/docs/articles/refunds"}',
                           '[#5](/app/accounts/7/conversations/5)'], run_id: 1)
    end

    {
      'a link with a title' => ['See [a](https://example.com/p "t").', 'See a.'],
      'an image with a title' => ['See ![a](//example.com/p.png "t").', 'See a.'],
      'an image with a destination in angle brackets' => ['See ![a](<https://example.com/p.png>).', 'See a.'],
      'a reference link' => ["See [a][1].\n\n[1]: https://example.com/p\n", "See a.\n\n"],
      'a reference image with a title' => ["See ![a][R].\n\n[r]: //example.com/p.png 'title'\n", "See a.\n\n"],
      'a collapsed reference link' => ["See [a][].\n\n[a]: <https://example.com/p>\n", "See a.\n\n"],
      'an autolink' => ['See <https://example.com/p>.', 'See .'],
      'an upper-case autolink' => ['See <HTTPS://EXAMPLE.COM/p>.', 'See .'],
      'an email autolink' => ['Write to <team@example.com>.', 'Write to team@example.com.'],
      'an upper-case link' => ['See [a](HTTPS://example.com/p).', 'See a.'],
      'an upper-case bare URL' => ['See HTTPS://example.com/p.', 'See .'],
      'a bare URL without a scheme' => ['See //example.com/p.', 'See .'],
      'an HTML link' => ['See <a href="https://example.com/p">a</a>.', 'See a.'],
      'an upper-case HTML link' => ["See <A HREF='//example.com/p'>a</A>.", 'See a.'],
      'an HTML image' => ['See <img src="https://example.com/p.png" alt="a">.', 'See .'],
      'an upper-case HTML image' => ['See <IMG SRC=//example.com/p.png>.', 'See .'],
      'a link inside another link' => ['See [[a](https://example.com/p)](https://example.com/q).', 'See a.'],
      'a link inside a known HTML link' => ['See <a href="https://help.example.com/hc/docs/articles/refunds">a https://example.com/p</a>.',
                                            'See <a href="https://help.example.com/hc/docs/articles/refunds">a </a>.'],
      'a link after a chart marker inside code' => ["```\n[copilot-chart:12]\n[a](https://example.com/p)\n```\n",
                                                    "```\n[copilot-chart:12]\na\n```\n"],
      'a URL after a chart marker inside code' => ["```\n[copilot-chart:12]\nhttps://example.com/p\n```\n",
                                                   "```\n[copilot-chart:12]\n\n```\n"],
      'a URL after a chart marker inside a code span' => ['`a [copilot-chart:12] https://example.com/p b`', '`a [copilot-chart:12]  b`'],
      'a link the patterns do not read' => ['See [a\\]b](https://example.com/p).', 'See \\[a\\\\]b\\]().']
    }.each do |form, (draft, stripped)|
      it "removes #{form} to an unknown target" do
        expect(check.strip(draft)).to eq(stripped)
      end
    end

    [
      'See [Refunds](https://help.example.com/hc/docs/articles/refunds "Refunds").',
      "See [Refunds][1].\n\n[1]: https://help.example.com/hc/docs/articles/refunds\n",
      'See <https://help.example.com/hc/docs/articles/refunds>.',
      'See <a href="https://help.example.com/hc/docs/articles/refunds">Refunds</a>.',
      'See [#5](/app/accounts/7/conversations/5) and https://help.example.com/hc/docs/articles/refunds.',
      'See the code `a // b` and the path /app/accounts/7//conversations.',
      "Add `<img src=\"https://example.com/p.png\">`:\n\n```\n// https://example.com/p\n<a href=\"https://example.com/p\">a</a>\n```\n",
      'See <div data-action="show">https://help.example.com/hc/docs/articles/refunds</div> and [#5](/app/accounts/7/conversations/5).'
    ].each do |draft|
      it "keeps #{draft.lines.first.strip}" do
        expect(check.strip(draft)).to eq(draft)
      end
    end
  end
end
