import {
  CAPTAIN_POSES,
  CAPTAIN_PROPS,
  SLIDE_THEMES,
  STAT_THEME_CYCLE,
  buildSlides,
  formatCount,
  formatDuration,
  formatDayOfYear,
  formatHourOfDay,
  hasReviewActivity,
} from '../slides';

const t = (key, named, plural) => {
  const count = typeof named === 'number' ? named : plural;
  const values = typeof named === 'object' ? named : {};
  const suffix = Object.keys(values).length ? JSON.stringify(values) : '';
  return count === undefined ? `${key}${suffix}` : `${key}#${count}${suffix}`;
};

const context = { t, locale: 'en-US', userName: 'Sam' };

const emptyYear = {
  year: 2026,
  total_conversations: 0,
  replies_sent: 0,
  private_notes_sent: 0,
  resolved_conversations: 0,
  busiest_day: null,
  busiest_hour: null,
  avg_first_response_seconds: null,
  csat: null,
};

const fullYear = {
  year: 2026,
  total_conversations: 1240,
  replies_sent: 7300,
  private_notes_sent: 420,
  resolved_conversations: 980,
  busiest_day: { date: '2026-03-10', count: 47 },
  busiest_hour: 14,
  avg_first_response_seconds: 245,
  csat: { total: 120, average_rating: 4.63, five_star_count: 96 },
};

describe('buildSlides', () => {
  it('opens with the year and closes with the summary', () => {
    const slides = buildSlides(emptyYear, context);

    expect(slides.map(slide => slide.key)).toEqual(['intro', 'summary']);
    expect(slides[0]).toMatchObject({
      lead: 'YEAR_IN_REVIEW.INTRO.LEAD{"name":"Sam"}',
      giant: '2026',
      unit: 'YEAR_IN_REVIEW.INTRO.UNIT',
      remark: 'YEAR_IN_REVIEW.INTRO.REMARK',
    });
    expect(slides[1]).toMatchObject({
      lead: 'YEAR_IN_REVIEW.SUMMARY.LEAD',
      giant: '2026',
      unit: null,
      highlight: null,
      tiles: [],
      shareTiles: [],
    });
  });

  it('greets without a name when the agent has none', () => {
    const slides = buildSlides(emptyYear, { ...context, userName: '' });

    expect(slides[0].lead).toBe('YEAR_IN_REVIEW.INTRO.LEAD_WITHOUT_NAME');
    expect(slides[1].remark).toBe(
      'YEAR_IN_REVIEW.SUMMARY.THANKS_WITHOUT_NAME\nYEAR_IN_REVIEW.SUMMARY.SEE_YOU{"nextYear":2027}'
    );
  });

  it('thanks the agent by name on the summary, with next year on its own line', () => {
    const summary = buildSlides(fullYear, context).at(-1);

    expect(summary.remark).toBe(
      'YEAR_IN_REVIEW.SUMMARY.THANKS{"name":"Sam"}\nYEAR_IN_REVIEW.SUMMARY.SEE_YOU{"nextYear":2027}'
    );
  });

  it('builds every slide in order for a full year', () => {
    const slides = buildSlides(fullYear, context);

    expect(slides.map(slide => slide.key)).toEqual([
      'intro',
      'conversations',
      'replies',
      'private-notes',
      'resolved',
      'busiest-day',
      'first-response',
      'csat',
      'summary',
    ]);
  });

  it('frames the year in violet and cycles stat colors so neighbors differ', () => {
    const themes = buildSlides(fullYear, context).map(slide => slide.theme);

    expect(themes[0]).toBe(SLIDE_THEMES.VIOLET);
    expect(themes.at(-1)).toBe(SLIDE_THEMES.VIOLET);
    expect(themes.slice(1, 1 + STAT_THEME_CYCLE.length)).toEqual(
      STAT_THEME_CYCLE
    );
    themes.slice(1).forEach((theme, index) => {
      expect(theme).not.toBe(themes[index]);
    });
  });

  it('keeps stat colors in order when a stat is skipped', () => {
    const slides = buildSlides({ ...fullYear, replies_sent: 0 }, context);

    expect(slides[2].key).toBe('private-notes');
    expect(slides[2].theme).toBe(STAT_THEME_CYCLE[1]);
  });

  it('has Captain wave in, hold up each stat and celebrate out', () => {
    const slides = buildSlides(fullYear, context);

    expect(slides[0].character).toEqual({ pose: CAPTAIN_POSES.WAVE });
    expect(slides.at(-1).character).toEqual({
      pose: CAPTAIN_POSES.CELEBRATE,
    });
    expect(slides.slice(1, -1).map(slide => slide.character.prop)).toEqual([
      CAPTAIN_PROPS.CONVERSATIONS,
      CAPTAIN_PROPS.REPLIES,
      CAPTAIN_PROPS.NOTES,
      CAPTAIN_PROPS.RESOLVED,
      CAPTAIN_PROPS.DAY,
      CAPTAIN_PROPS.REPLY_TIME,
      CAPTAIN_PROPS.RATING,
    ]);
    slides.slice(1, -1).forEach(slide => {
      expect(slide.character.pose).toBe(CAPTAIN_POSES.HOLD);
      expect(slide.character.icon).toMatch(/^i-ph-[a-z-]+-duotone$/);
    });
  });

  it('formats the number and unit for each stat', () => {
    const byKey = Object.fromEntries(
      buildSlides(fullYear, context).map(slide => [
        slide.key,
        { giant: slide.giant, unit: slide.unit },
      ])
    );

    expect(byKey.conversations).toEqual({
      giant: '1,240',
      unit: 'YEAR_IN_REVIEW.CONVERSATIONS.UNIT#1240',
    });
    expect(byKey['busiest-day']).toEqual({
      giant: 'Mar 10',
      unit: 'YEAR_IN_REVIEW.BUSIEST_DAY.UNIT#47{"count":"47"}',
    });
    expect(byKey['first-response']).toEqual({
      giant: '4',
      unit: 'YEAR_IN_REVIEW.FIRST_RESPONSE.UNIT{"unit":"YEAR_IN_REVIEW.FIRST_RESPONSE.UNITS.MINUTES#4"}',
    });
    expect(byKey.csat).toEqual({
      giant: '4.6',
      unit: 'YEAR_IN_REVIEW.CSAT.UNIT',
    });
    expect(byKey['private-notes']).toEqual({
      giant: '420',
      unit: 'YEAR_IN_REVIEW.PRIVATE_NOTES.UNIT#420',
    });
  });

  it('mentions the peak hour on the busiest day, when there is one', () => {
    const findBusiestDay = data =>
      buildSlides(data, context).find(slide => slide.key === 'busiest-day');

    expect(findBusiestDay(fullYear).remark).toBe(
      'YEAR_IN_REVIEW.BUSIEST_DAY.PEAK_HOUR{"hour":"2 PM"}'
    );
    expect(findBusiestDay({ ...fullYear, busiest_hour: null }).remark).toBe(
      null
    );
  });

  it("shows the peak hour in the viewer's time zone", () => {
    const busiestDay = buildSlides(fullYear, {
      ...context,
      timeZone: 'Asia/Kolkata',
    }).find(slide => slide.key === 'busiest-day');

    expect(busiestDay.remark).toBe(
      'YEAR_IN_REVIEW.BUSIEST_DAY.PEAK_HOUR{"hour":"7 PM"}'
    );
  });

  it('skips the first response slide when the average is over 30 days', () => {
    const keysFor = seconds =>
      buildSlides(
        { ...fullYear, avg_first_response_seconds: seconds },
        context
      ).map(slide => slide.key);

    expect(keysFor(30 * 86400)).toContain('first-response');
    expect(keysFor(30 * 86400 + 1)).not.toContain('first-response');
  });

  it('skips the CSAT slide with too few ratings or a low average', () => {
    const keysFor = csat =>
      buildSlides({ ...fullYear, csat }, context).map(slide => slide.key);

    expect(
      keysFor({ total: 5, average_rating: 3.5, five_star_count: 2 })
    ).toContain('csat');
    expect(
      keysFor({ total: 4, average_rating: 5, five_star_count: 4 })
    ).not.toContain('csat');
    expect(
      keysFor({ total: 120, average_rating: 3.4, five_star_count: 30 })
    ).not.toContain('csat');
  });

  it('formats large CSAT counts with separators', () => {
    const remarkFor = csat =>
      buildSlides({ ...fullYear, csat }, context).find(
        slide => slide.key === 'csat'
      ).remark;

    expect(
      remarkFor({ total: 2784, average_rating: 5, five_star_count: 2503 })
    ).toBe('YEAR_IN_REVIEW.CSAT.FIVE_STARS#2503{"count":"2,503"}');
    expect(
      remarkFor({ total: 2784, average_rating: 4, five_star_count: 0 })
    ).toBe('YEAR_IN_REVIEW.CSAT.TOTAL#2784{"count":"2,784"}');
  });

  it('skips the first response slide when the average is zero', () => {
    const keys = buildSlides(
      { ...fullYear, avg_first_response_seconds: 0 },
      context
    ).map(slide => slide.key);

    expect(keys).not.toContain('first-response');
  });

  it('skips the replies-per-day remark below one a day', () => {
    const findReplies = data =>
      buildSlides(data, context).find(slide => slide.key === 'replies');

    expect(findReplies(fullYear).remark).toBe(
      'YEAR_IN_REVIEW.REPLIES.PER_DAY{"count":"20"}'
    );
    expect(findReplies({ ...fullYear, replies_sent: 100 }).remark).toBe(null);
  });

  it('picks the private notes remark by volume', () => {
    const remarkFor = count =>
      buildSlides({ ...fullYear, private_notes_sent: count }, context).find(
        slide => slide.key === 'private-notes'
      ).remark;

    expect(remarkFor(12)).toBe('YEAR_IN_REVIEW.PRIVATE_NOTES.REMARKS.FEW');
    expect(remarkFor(420)).toBe('YEAR_IN_REVIEW.PRIVATE_NOTES.REMARKS.SOME');
    expect(remarkFor(5000)).toBe('YEAR_IN_REVIEW.PRIVATE_NOTES.REMARKS.MANY');
  });

  it('leads the summary with conversations as one phrase', () => {
    const summary = buildSlides(fullYear, context).at(-1);

    expect(summary.highlight).toEqual({
      value: '1,240',
      unit: 'YEAR_IN_REVIEW.CONVERSATIONS.UNIT#1240',
      detail: 'YEAR_IN_REVIEW.SUMMARY.PER_DAY{"count":"3"}',
      icon: 'i-ph-chats-circle-duotone',
    });
  });

  it('drops the daily average under one conversation a day', () => {
    const summary = buildSlides(
      { ...fullYear, total_conversations: 100 },
      context
    ).at(-1);

    expect(summary.highlight.detail).toBe(null);
  });

  it('gives every other stat a tile with its slide icon and color, and the full date', () => {
    const slides = buildSlides(fullYear, context);
    const summary = slides.at(-1);
    const statSlides = slides.slice(2, -1);

    expect(summary.tiles.map(tile => tile.key)).toEqual(
      statSlides.map(slide => slide.key)
    );
    expect(summary.tiles[0]).toEqual({
      key: 'replies',
      label: 'YEAR_IN_REVIEW.SUMMARY.LABELS.REPLIES',
      value: '7,300',
      icon: 'i-ph-paper-plane-tilt-duotone',
      chip: STAT_THEME_CYCLE[1].chip,
    });
    expect(summary.tiles.find(tile => tile.key === 'busiest-day').value).toBe(
      'March 10'
    );
  });

  it('shares four stats, preferring conversations, replies, resolved and rating', () => {
    const shareKeys = data =>
      buildSlides(data, context)
        .at(-1)
        .shareTiles.map(tile => tile.key);

    expect(shareKeys(fullYear)).toEqual([
      'conversations',
      'replies',
      'resolved',
      'csat',
    ]);
    expect(shareKeys({ ...fullYear, csat: null, replies_sent: 0 })).toEqual([
      'conversations',
      'resolved',
      'private-notes',
      'busiest-day',
    ]);
  });
});

describe('formatters', () => {
  it('compacts very large counts', () => {
    expect(formatCount(99999, 'en-US')).toBe('99,999');
    expect(formatCount(1250000, 'en-US')).toBe('1.3M');
  });

  it('picks the largest whole duration unit', () => {
    expect(formatDuration(42)).toEqual({ value: 42, unitKey: 'SECONDS' });
    expect(formatDuration(3 * 3600)).toEqual({ value: 3, unitKey: 'HOURS' });
    expect(formatDuration(2 * 86400)).toEqual({ value: 2, unitKey: 'DAYS' });
  });

  it('reads the busiest day as a calendar date, not a UTC instant', () => {
    expect(formatDayOfYear('2026-01-01', 'en-US')).toBe('January 1');
  });

  it('converts the UTC peak hour with the offset in effect on that day', () => {
    const hour = 14;
    const zone = 'America/New_York';

    expect(formatHourOfDay(hour, '2026-01-15', 'en-US', zone)).toBe('9 AM');
    expect(formatHourOfDay(hour, '2026-07-15', 'en-US', zone)).toBe('10 AM');
  });
});

describe('hasReviewActivity', () => {
  it('is false when every stat is empty', () => {
    expect(hasReviewActivity(emptyYear)).toBe(false);
    expect(
      hasReviewActivity({ ...emptyYear, avg_first_response_seconds: 0 })
    ).toBe(false);
  });

  it('is false when every value is null, zero or empty', () => {
    const nullYear = Object.fromEntries(
      Object.keys(emptyYear).map(key => [key, null])
    );

    expect(hasReviewActivity(nullYear)).toBe(false);
    expect(hasReviewActivity({})).toBe(false);
    expect(hasReviewActivity({ ...emptyYear, busiest_day: {}, csat: {} })).toBe(
      false
    );
  });

  it('is true when any stat would get a slide', () => {
    expect(hasReviewActivity(fullYear)).toBe(true);
    expect(hasReviewActivity({ ...emptyYear, replies_sent: 3 })).toBe(true);
    expect(
      hasReviewActivity({
        ...emptyYear,
        csat: { total: 5, average_rating: 5, five_star_count: 5 },
      })
    ).toBe(true);
  });

  it('is false when the only stat is a slide that is held back', () => {
    expect(
      hasReviewActivity({
        ...emptyYear,
        csat: { total: 1, average_rating: 5, five_star_count: 1 },
      })
    ).toBe(false);
  });
});
