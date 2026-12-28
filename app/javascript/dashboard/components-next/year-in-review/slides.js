export const REVIEW_YEAR = 2026;

export const SLIDE_THEMES = {
  VIOLET: {
    page: 'bg-n-violet-3',
    pixels: 'text-n-violet-6',
    edge: 'border-n-violet-5',
    tail: 'stroke-n-violet-5',
    shadow: 'shadow-n-violet-6',
    accent: 'text-n-violet-11',
    chip: 'bg-n-violet-3 text-n-violet-11',
  },
  BLUE: {
    page: 'bg-n-blue-3',
    pixels: 'text-n-blue-6',
    edge: 'border-n-blue-5',
    tail: 'stroke-n-blue-5',
    shadow: 'shadow-n-blue-6',
    accent: 'text-n-blue-11',
    chip: 'bg-n-blue-3 text-n-blue-11',
  },
  TEAL: {
    page: 'bg-n-teal-3',
    pixels: 'text-n-teal-6',
    edge: 'border-n-teal-5',
    tail: 'stroke-n-teal-5',
    shadow: 'shadow-n-teal-6',
    accent: 'text-n-teal-11',
    chip: 'bg-n-teal-3 text-n-teal-11',
  },
  AMBER: {
    page: 'bg-n-amber-3',
    pixels: 'text-n-amber-6',
    edge: 'border-n-amber-5',
    tail: 'stroke-n-amber-5',
    shadow: 'shadow-n-amber-6',
    accent: 'text-n-amber-11',
    chip: 'bg-n-amber-3 text-n-amber-11',
  },
  RUBY: {
    page: 'bg-n-ruby-3',
    pixels: 'text-n-ruby-6',
    edge: 'border-n-ruby-5',
    tail: 'stroke-n-ruby-5',
    shadow: 'shadow-n-ruby-6',
    accent: 'text-n-ruby-11',
    chip: 'bg-n-ruby-3 text-n-ruby-11',
  },
};

export const STAT_THEME_CYCLE = [
  SLIDE_THEMES.BLUE,
  SLIDE_THEMES.TEAL,
  SLIDE_THEMES.AMBER,
  SLIDE_THEMES.RUBY,
];

export const CAPTAIN_POSES = {
  WAVE: 'wave',
  HOLD: 'hold',
  CELEBRATE: 'celebrate',
};

export const CAPTAIN_PROPS = {
  CONVERSATIONS: 'conversations',
  REPLIES: 'replies',
  NOTES: 'notes',
  RESOLVED: 'resolved',
  DAY: 'day',
  REPLY_TIME: 'reply-time',
  RATING: 'rating',
};

const SLIDE_CHARACTERS = {
  intro: { pose: CAPTAIN_POSES.WAVE },
  conversations: {
    pose: CAPTAIN_POSES.HOLD,
    prop: CAPTAIN_PROPS.CONVERSATIONS,
    icon: 'i-ph-chats-circle-duotone',
  },
  replies: {
    pose: CAPTAIN_POSES.HOLD,
    prop: CAPTAIN_PROPS.REPLIES,
    icon: 'i-ph-paper-plane-tilt-duotone',
  },
  'private-notes': {
    pose: CAPTAIN_POSES.HOLD,
    prop: CAPTAIN_PROPS.NOTES,
    icon: 'i-ph-note-duotone',
  },
  resolved: {
    pose: CAPTAIN_POSES.HOLD,
    prop: CAPTAIN_PROPS.RESOLVED,
    icon: 'i-ph-check-circle-duotone',
  },
  'busiest-day': {
    pose: CAPTAIN_POSES.HOLD,
    prop: CAPTAIN_PROPS.DAY,
    icon: 'i-ph-calendar-dots-duotone',
  },
  'first-response': {
    pose: CAPTAIN_POSES.HOLD,
    prop: CAPTAIN_PROPS.REPLY_TIME,
    icon: 'i-ph-timer-duotone',
  },
  csat: {
    pose: CAPTAIN_POSES.HOLD,
    prop: CAPTAIN_PROPS.RATING,
    icon: 'i-ph-star-duotone',
  },
  summary: { pose: CAPTAIN_POSES.CELEBRATE },
};

const SHARE_STAT_KEYS = ['conversations', 'replies', 'resolved', 'csat'];
const SHARE_STAT_COUNT = 4;

const DAYS_IN_YEAR = 365;
const COMPACT_NUMBER_THRESHOLD = 100000;

const CONVERSATION_REMARK_TIERS = [
  { max: 50, key: '0_50' },
  { max: 100, key: '50_100' },
  { max: 500, key: '100_500' },
  { max: 2000, key: '500_2000' },
  { max: 10000, key: '2000_10000' },
  { max: Infinity, key: '10000_PLUS' },
];

const PRIVATE_NOTE_REMARK_TIERS = [
  { max: 50, key: 'FEW' },
  { max: 500, key: 'SOME' },
  { max: Infinity, key: 'MANY' },
];

const FIRST_RESPONSE_REMARK_TIERS = [
  { maxSeconds: 2 * 60, key: 'UNDER_2_MINUTES' },
  { maxSeconds: 15 * 60, key: 'UNDER_15_MINUTES' },
  { maxSeconds: 2 * 60 * 60, key: 'UNDER_2_HOURS' },
  { maxSeconds: Infinity, key: 'LONGER' },
];

const MAX_FIRST_RESPONSE_SECONDS = 30 * 24 * 60 * 60;
const MIN_CSAT_RESPONSES = 5;
const MIN_CSAT_RATING = 3.5;

const DURATION_UNITS = [
  { key: 'DAYS', seconds: 24 * 60 * 60 },
  { key: 'HOURS', seconds: 60 * 60 },
  { key: 'MINUTES', seconds: 60 },
  { key: 'SECONDS', seconds: 1 },
];

export const formatCount = (count, locale) => {
  const options =
    count >= COMPACT_NUMBER_THRESHOLD
      ? { notation: 'compact', maximumFractionDigits: 1 }
      : {};
  return new Intl.NumberFormat(locale, options).format(count);
};

export const formatDuration = seconds => {
  const unit =
    DURATION_UNITS.find(candidate => seconds >= candidate.seconds) ||
    DURATION_UNITS[DURATION_UNITS.length - 1];
  return { value: Math.round(seconds / unit.seconds), unitKey: unit.key };
};

export const formatDayOfYear = (isoDate, locale, month = 'long') => {
  const [year, monthIndex, day] = isoDate.split('-').map(Number);
  return new Date(year, monthIndex - 1, day).toLocaleDateString(locale, {
    month,
    day: 'numeric',
  });
};

export const formatHourOfDay = (hour, isoDate, locale, timeZone) => {
  const [year, monthIndex, day] = isoDate.split('-').map(Number);
  const peak = new Date(Date.UTC(year, monthIndex - 1, day, hour));
  return peak.toLocaleTimeString(locale, { hour: 'numeric', timeZone });
};

const introSlide = (data, { t, userName }) => ({
  key: 'intro',
  lead: userName
    ? t('YEAR_IN_REVIEW.INTRO.LEAD', { name: userName })
    : t('YEAR_IN_REVIEW.INTRO.LEAD_WITHOUT_NAME'),
  giant: String(data.year),
  unit: t('YEAR_IN_REVIEW.INTRO.UNIT'),
  remark: t('YEAR_IN_REVIEW.INTRO.REMARK'),
  summary: null,
});

const conversationsSlide = (data, { t, locale }) => {
  const count = data.total_conversations;
  const tier = CONVERSATION_REMARK_TIERS.find(({ max }) => count <= max);
  return {
    key: 'conversations',
    lead: t('YEAR_IN_REVIEW.CONVERSATIONS.LEAD'),
    giant: formatCount(count, locale),
    unit: t('YEAR_IN_REVIEW.CONVERSATIONS.UNIT', count),
    remark: t(`YEAR_IN_REVIEW.CONVERSATIONS.REMARKS.${tier.key}`),
    summary: {
      label: t('YEAR_IN_REVIEW.SUMMARY.LABELS.CONVERSATIONS'),
      value: formatCount(count, locale),
    },
  };
};

const repliesSlide = (data, { t, locale }) => {
  const count = data.replies_sent;
  const perDay = Math.round(count / DAYS_IN_YEAR);
  return {
    key: 'replies',
    lead: t('YEAR_IN_REVIEW.REPLIES.LEAD'),
    giant: formatCount(count, locale),
    unit: t('YEAR_IN_REVIEW.REPLIES.UNIT', count),
    remark:
      perDay >= 1
        ? t('YEAR_IN_REVIEW.REPLIES.PER_DAY', {
            count: formatCount(perDay, locale),
          })
        : null,
    summary: {
      label: t('YEAR_IN_REVIEW.SUMMARY.LABELS.REPLIES'),
      value: formatCount(count, locale),
    },
  };
};

const privateNotesSlide = (data, { t, locale }) => {
  const count = data.private_notes_sent;
  const tier = PRIVATE_NOTE_REMARK_TIERS.find(({ max }) => count <= max);
  return {
    key: 'private-notes',
    lead: t('YEAR_IN_REVIEW.PRIVATE_NOTES.LEAD'),
    giant: formatCount(count, locale),
    unit: t('YEAR_IN_REVIEW.PRIVATE_NOTES.UNIT', count),
    remark: t(`YEAR_IN_REVIEW.PRIVATE_NOTES.REMARKS.${tier.key}`),
    summary: {
      label: t('YEAR_IN_REVIEW.SUMMARY.LABELS.PRIVATE_NOTES'),
      value: formatCount(count, locale),
    },
  };
};

const resolvedSlide = (data, { t, locale }) => {
  const count = data.resolved_conversations;
  return {
    key: 'resolved',
    lead: t('YEAR_IN_REVIEW.RESOLVED.LEAD'),
    giant: formatCount(count, locale),
    unit: t('YEAR_IN_REVIEW.CONVERSATIONS.UNIT', count),
    remark: t('YEAR_IN_REVIEW.RESOLVED.REMARK'),
    summary: {
      label: t('YEAR_IN_REVIEW.SUMMARY.LABELS.RESOLVED'),
      value: formatCount(count, locale),
    },
  };
};

const busiestDaySlide = (data, { t, locale, timeZone }) => {
  const { date, count } = data.busiest_day;
  const hasPeakHour =
    data.busiest_hour !== null && data.busiest_hour !== undefined;
  return {
    key: 'busiest-day',
    lead: t('YEAR_IN_REVIEW.BUSIEST_DAY.LEAD'),
    giant: formatDayOfYear(date, locale, 'short'),
    unit: t(
      'YEAR_IN_REVIEW.BUSIEST_DAY.UNIT',
      { count: formatCount(count, locale) },
      count
    ),
    remark: hasPeakHour
      ? t('YEAR_IN_REVIEW.BUSIEST_DAY.PEAK_HOUR', {
          hour: formatHourOfDay(data.busiest_hour, date, locale, timeZone),
        })
      : null,
    summary: {
      label: t('YEAR_IN_REVIEW.SUMMARY.LABELS.BUSIEST_DAY'),
      value: formatDayOfYear(date, locale),
    },
  };
};

const firstResponseSlide = (data, { t, locale }) => {
  const seconds = data.avg_first_response_seconds;
  const { value, unitKey } = formatDuration(seconds);
  const tier = FIRST_RESPONSE_REMARK_TIERS.find(
    ({ maxSeconds }) => seconds < maxSeconds
  );
  const unit = t(`YEAR_IN_REVIEW.FIRST_RESPONSE.UNITS.${unitKey}`, value);
  return {
    key: 'first-response',
    lead: t('YEAR_IN_REVIEW.FIRST_RESPONSE.LEAD'),
    giant: formatCount(value, locale),
    unit: t('YEAR_IN_REVIEW.FIRST_RESPONSE.UNIT', { unit }),
    remark: t(`YEAR_IN_REVIEW.FIRST_RESPONSE.REMARKS.${tier.key}`),
    summary: {
      label: t('YEAR_IN_REVIEW.SUMMARY.LABELS.FIRST_RESPONSE'),
      value: `${formatCount(value, locale)} ${unit}`,
    },
  };
};

const csatSlide = (data, { t, locale }) => {
  const {
    average_rating: averageRating,
    five_star_count: fiveStars,
    total,
  } = data.csat;
  const rating = new Intl.NumberFormat(locale, {
    minimumFractionDigits: 1,
    maximumFractionDigits: 1,
  }).format(averageRating);
  return {
    key: 'csat',
    lead: t('YEAR_IN_REVIEW.CSAT.LEAD'),
    giant: rating,
    unit: t('YEAR_IN_REVIEW.CSAT.UNIT'),
    remark:
      fiveStars > 0
        ? t(
            'YEAR_IN_REVIEW.CSAT.FIVE_STARS',
            { count: formatCount(fiveStars, locale) },
            fiveStars
          )
        : t(
            'YEAR_IN_REVIEW.CSAT.TOTAL',
            { count: formatCount(total, locale) },
            total
          ),
    summary: {
      label: t('YEAR_IN_REVIEW.SUMMARY.LABELS.CSAT'),
      value: `${rating} / 5`,
    },
  };
};

const conversationsHighlight = (data, { t, locale }) => {
  const count = data.total_conversations;
  if (!count) return null;
  const perDay = Math.round(count / DAYS_IN_YEAR);
  return {
    value: formatCount(count, locale),
    unit: t('YEAR_IN_REVIEW.CONVERSATIONS.UNIT', count),
    detail:
      perDay >= 1
        ? t('YEAR_IN_REVIEW.SUMMARY.PER_DAY', {
            count: formatCount(perDay, locale),
          })
        : null,
    icon: SLIDE_CHARACTERS.conversations.icon,
  };
};

const summarySlide = (data, { t, userName }) => {
  const thanks = userName
    ? t('YEAR_IN_REVIEW.SUMMARY.THANKS', { name: userName })
    : t('YEAR_IN_REVIEW.SUMMARY.THANKS_WITHOUT_NAME');
  const seeYou = t('YEAR_IN_REVIEW.SUMMARY.SEE_YOU', {
    nextYear: data.year + 1,
  });
  return {
    key: 'summary',
    year: data.year,
    lead: t('YEAR_IN_REVIEW.SUMMARY.LEAD'),
    giant: String(data.year),
    unit: null,
    remark: `${thanks}\n${seeYou}`,
    summary: null,
  };
};

const themeFor = (key, statIndex) => {
  if (key === 'intro' || key === 'summary') return SLIDE_THEMES.VIOLET;
  return STAT_THEME_CYCLE[statIndex % STAT_THEME_CYCLE.length];
};

const STAT_SLIDES = [
  { isShown: data => data.total_conversations > 0, build: conversationsSlide },
  { isShown: data => data.replies_sent > 0, build: repliesSlide },
  { isShown: data => data.private_notes_sent > 0, build: privateNotesSlide },
  { isShown: data => data.resolved_conversations > 0, build: resolvedSlide },
  { isShown: data => data.busiest_day?.count > 0, build: busiestDaySlide },
  {
    isShown: data =>
      data.avg_first_response_seconds > 0 &&
      data.avg_first_response_seconds <= MAX_FIRST_RESPONSE_SECONDS,
    build: firstResponseSlide,
  },
  {
    isShown: data =>
      data.csat?.total >= MIN_CSAT_RESPONSES &&
      data.csat.average_rating >= MIN_CSAT_RATING,
    build: csatSlide,
  },
];

export const hasReviewActivity = data =>
  STAT_SLIDES.some(({ isShown }) => isShown(data));

export const buildSlides = (data, context) => {
  const statSlides = STAT_SLIDES.filter(({ isShown }) => isShown(data))
    .map(({ build }) => build(data, context))
    .map((slide, index) => ({
      ...slide,
      theme: themeFor(slide.key, index),
      character: SLIDE_CHARACTERS[slide.key],
    }));

  const tiles = statSlides.map(slide => ({
    key: slide.key,
    ...slide.summary,
    icon: slide.character.icon,
    chip: slide.theme.chip,
  }));

  const summary = {
    ...summarySlide(data, context),
    theme: SLIDE_THEMES.VIOLET,
    character: SLIDE_CHARACTERS.summary,
    highlight: conversationsHighlight(data, context),
    tiles: tiles.filter(tile => tile.key !== 'conversations'),
    shareTiles: SHARE_STAT_KEYS.map(key => tiles.find(tile => tile.key === key))
      .filter(Boolean)
      .concat(tiles.filter(tile => !SHARE_STAT_KEYS.includes(tile.key)))
      .slice(0, SHARE_STAT_COUNT),
  };

  const intro = {
    ...introSlide(data, context),
    theme: SLIDE_THEMES.VIOLET,
    character: SLIDE_CHARACTERS.intro,
  };

  return [intro, ...statSlides, summary];
};
