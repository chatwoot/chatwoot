<script setup>
import { ref } from 'vue';
import { useStore } from 'vuex';
import { useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import YearInReviewBanner from './YearInReviewBanner.vue';
import YearInReviewModal from './YearInReviewModal.vue';
import Button from 'dashboard/components-next/button/Button.vue';

const ACCOUNT_ID = 1;
const REVIEW_KEY = `year_in_review_${ACCOUNT_ID}_2026`;
const DEFAULT_LOCALE = 'en';

const averageYear = {
  year: 2026,
  total_conversations: 40,
  replies_sent: 300,
  private_notes_sent: 5,
  resolved_conversations: 30,
  busiest_day: { date: '2026-05-05', count: 6 },
  busiest_hour: 10,
  avg_first_response_seconds: 900,
  csat: null,
};

const busyYear = {
  year: 2026,
  total_conversations: 1740,
  replies_sent: 13913,
  private_notes_sent: 483,
  resolved_conversations: 1090,
  busiest_day: { date: '2026-03-10', count: 117 },
  busiest_hour: 20,
  avg_first_response_seconds: 4159,
  csat: { total: 536, average_rating: 5, five_star_count: 284 },
};

const heavyYear = {
  year: 2026,
  total_conversations: 16854,
  replies_sent: 127569,
  private_notes_sent: 15803,
  resolved_conversations: 20486,
  busiest_day: { date: '2026-11-27', count: 828 },
  busiest_hour: 23,
  avg_first_response_seconds: 107886,
  csat: { total: 1851, average_rating: 5, five_star_count: 1221 },
};

const largestYear = {
  year: 2026,
  total_conversations: 306253,
  replies_sent: 1660118,
  private_notes_sent: 325037,
  resolved_conversations: 316868,
  busiest_day: { date: '2026-11-27', count: 20399 },
  busiest_hour: 23,
  avg_first_response_seconds: 15667954,
  csat: { total: 2784, average_rating: 5, five_star_count: 2503 },
};

const PERCENTILE_CASES = [
  {
    key: 'light',
    label: 'Light year (p25)',
    review: {
      year: 2026,
      total_conversations: 0,
      replies_sent: 2,
      private_notes_sent: 0,
      resolved_conversations: 0,
      busiest_day: null,
      busiest_hour: 9,
      avg_first_response_seconds: 0,
      csat: null,
    },
  },
  {
    key: 'typical',
    label: 'Typical year (p50)',
    review: {
      year: 2026,
      total_conversations: 15,
      replies_sent: 92,
      private_notes_sent: 0,
      resolved_conversations: 2,
      busiest_day: { date: '2026-06-18', count: 10 },
      busiest_hour: 13,
      avg_first_response_seconds: 0,
      csat: { total: 20, average_rating: 4.2, five_star_count: 11 },
    },
  },
  {
    key: 'active',
    label: 'Active year (p75)',
    review: {
      year: 2026,
      total_conversations: 245,
      replies_sent: 2159,
      private_notes_sent: 21,
      resolved_conversations: 69,
      busiest_day: { date: '2026-09-02', count: 39 },
      busiest_hour: 17,
      avg_first_response_seconds: 0,
      csat: { total: 161, average_rating: 4.8, five_star_count: 69 },
    },
  },
  { key: 'busy', label: 'Busy year (p90)', review: busyYear },
  { key: 'heavy', label: 'Heavy year (p99)', review: heavyYear },
  { key: 'largest', label: 'Largest numbers', review: largestYear },
];

const MISSING_DATA_CASES = [
  {
    key: 'timed-out',
    label: 'Queries timed out (nulls)',
    review: {
      ...averageYear,
      replies_sent: null,
      private_notes_sent: null,
      resolved_conversations: null,
      busiest_hour: null,
      avg_first_response_seconds: null,
    },
  },
  {
    key: 'peak-hour-only',
    label: 'Peak hour, no busiest day',
    review: {
      ...averageYear,
      total_conversations: 0,
      busiest_day: null,
      busiest_hour: 5,
    },
  },
  {
    key: 'few-ratings',
    label: 'CSAT under 5 responses',
    review: {
      ...averageYear,
      csat: { total: 4, average_rating: 5, five_star_count: 4 },
    },
  },
  {
    key: 'low-rating',
    label: 'CSAT under 3.5',
    review: {
      ...averageYear,
      csat: { total: 30, average_rating: 3.3, five_star_count: 8 },
    },
  },
  {
    key: 'slow-first-response',
    label: 'First response over 30 days',
    review: { ...averageYear, avg_first_response_seconds: 2592001 },
  },
];

const ARABIC_MESSAGES = {
  YEAR_IN_REVIEW: {
    TITLE: '{year} الخاص بك، في لمحة',
    CLOSE: 'إغلاق',
    INTRO: {
      LEAD: 'مرحبًا {name}، هذا هو',
      LEAD_WITHOUT_NAME: 'مرحبًا، هذا هو',
      UNIT: 'عامك في لمحة',
      REMARK: 'لنستعرض عامك في المحادثات.',
    },
    CONVERSATIONS: {
      LEAD: 'هذا العام، أُسندت إليك',
      UNIT: 'محادثة | محادثات',
      REMARKS: {
        '0_50': 'كل صندوق وارد يبدأ بأول رد. وأنت كنت حاضرًا.',
        '50_100': 'ما يكفي لتعرف معظم عملائك الدائمين بأسمائهم.',
        '100_500': 'صندوق وارد مزدحم، وأبقيته يتحرك.',
        '500_2000': 'الحجم استمر في الارتفاع، وأنت أيضًا.',
        '2000_10000': 'هذا بحجم بلدة صغيرة من العملاء.',
        '10000_PLUS': 'هذه مدينة كاملة تطرق بابك.',
      },
    },
    REPLIES: {
      LEAD: 'لقد أرسلت',
      UNIT: 'رد | ردود',
      PER_DAY: 'أي نحو {count} في كل يوم من أيام السنة.',
    },
    PRIVATE_NOTES: {
      LEAD: 'خلف الكواليس، تركت',
      UNIT: 'ملاحظة خاصة | ملاحظات خاصة',
      REMARKS: {
        FEW: 'كل واحدة وفّرت على زميل سؤالًا.',
        SOME: 'هذا كثير من السياق لم يضطر فريقك للسؤال عنه.',
        MANY: 'صندوق وارد ثانٍ تقريبًا، كُتب لفريقك فقط.',
      },
    },
    RESOLVED: {
      LEAD: 'لقد حللت',
      REMARK: 'كل واحدة تمثل عميلًا غادر ومعه إجابة.',
    },
    BUSIEST_DAY: {
      LEAD: 'كان أكثر أيامك انشغالًا',
      UNIT: '{count} محادثة | {count} محادثات',
      PEAK_HOUR: 'أُرسلت معظم ردودك نحو الساعة {hour}.',
    },
    FIRST_RESPONSE: {
      LEAD: 'سمع العملاء ردك خلال',
      UNIT: '{unit} في المتوسط',
      UNITS: {
        SECONDS: 'ثانية | ثوانٍ',
        MINUTES: 'دقيقة | دقائق',
        HOURS: 'ساعة | ساعات',
        DAYS: 'يوم | أيام',
      },
      REMARKS: {
        UNDER_2_MINUTES: 'أسرع من معظم الإشعارات.',
        UNDER_15_MINUTES: 'بالكاد كان لدى العملاء وقت للتساؤل.',
        UNDER_2_HOURS: 'إيقاع ثابت، مع وقت لإتقان العمل.',
        LONGER: 'أخذت وقتك لتتقن العمل.',
      },
    },
    CSAT: {
      LEAD: 'قيّمك العملاء بـ',
      UNIT: 'من 5',
      FIVE_STARS: '{count} عميل منحك 5 نجوم. | {count} عملاء منحوك 5 نجوم.',
      TOTAL: 'من {count} تقييم. | من {count} تقييمات.',
    },
    SUMMARY: {
      LEAD: 'هكذا نختتم',
      PER_DAY: 'أي نحو {count} كل يوم',
      THANKS: 'شكرًا على كل رد، {name}.',
      THANKS_WITHOUT_NAME: 'شكرًا على كل رد.',
      SEE_YOU: 'نراك في {nextYear}.',
      SHARE_CTA: 'شارك عامي',
      LABELS: {
        CONVERSATIONS: 'المحادثات',
        REPLIES: 'الردود المرسلة',
        PRIVATE_NOTES: 'الملاحظات الخاصة',
        RESOLVED: 'المحلولة',
        BUSIEST_DAY: 'أكثر الأيام انشغالًا',
        FIRST_RESPONSE: 'وقت الرد الأول',
        CSAT: 'تقييم العملاء',
      },
    },
    NAVIGATION: {
      PREVIOUS: 'السابق',
      NEXT: 'التالي',
      SHARE: 'مشاركة',
      GO_TO_SLIDE: 'انتقل إلى الشريحة {number}',
    },
  },
};

const RUSSIAN_MESSAGES = {
  YEAR_IN_REVIEW: {
    TITLE: 'Ваш {year}: итоги',
    CLOSE: 'Закрыть',
    INTRO: {
      LEAD: 'Привет, {name}, это',
      LEAD_WITHOUT_NAME: 'Привет, это',
      UNIT: 'ваш год в итогах',
      REMARK: 'Давайте оглянемся на ваш год в диалогах.',
    },
    CONVERSATIONS: {
      LEAD: 'В этом году вам назначили',
      UNIT: 'диалог | диалогов',
      REMARKS: {
        '0_50': 'Каждый ящик начинается с первого ответа. Вы были на месте.',
        '50_100': 'Достаточно, чтобы знать постоянных клиентов по именам.',
        '100_500': 'Это загруженный ящик, и вы не давали ему стоять.',
        '500_2000': 'Объём рос. И вы вместе с ним.',
        '2000_10000': 'Это клиенты целого городка.',
        '10000_PLUS': 'Это целый город стучится в вашу дверь.',
      },
    },
    REPLIES: {
      LEAD: 'Вы отправили',
      UNIT: 'ответ | ответов',
      PER_DAY: 'Это примерно {count} в каждый день года.',
    },
    PRIVATE_NOTES: {
      LEAD: 'За кулисами вы оставили',
      UNIT: 'заметку | заметок',
      REMARKS: {
        FEW: 'Каждая избавила коллегу от вопроса.',
        SOME: 'Это много контекста, о котором команде не пришлось спрашивать.',
        MANY: 'Практически второй ящик, написанный для вашей команды.',
      },
    },
    RESOLVED: {
      LEAD: 'Вы решили',
      REMARK: 'Каждый — это клиент, который ушёл с ответом.',
    },
    BUSIEST_DAY: {
      LEAD: 'Ваш самый загруженный день',
      UNIT: '{count} диалог | {count} диалогов',
      PEAK_HOUR: 'Больше всего ответов вы отправляли около {hour}.',
    },
    FIRST_RESPONSE: {
      LEAD: 'Клиенты получали ответ за',
      UNIT: '{unit} в среднем',
      UNITS: {
        SECONDS: 'секунду | секунд',
        MINUTES: 'минуту | минут',
        HOURS: 'час | часов',
        DAYS: 'день | дней',
      },
      REMARKS: {
        UNDER_2_MINUTES: 'Быстрее большинства уведомлений.',
        UNDER_15_MINUTES: 'Клиенты едва успевали задуматься.',
        UNDER_2_HOURS: 'Ровный темп и время сделать всё правильно.',
        LONGER: 'Вы не торопились, чтобы сделать всё правильно.',
      },
    },
    CSAT: {
      LEAD: 'Клиенты оценили вас на',
      UNIT: 'из 5',
      FIVE_STARS:
        '{count} клиент поставил вам 5 звёзд. | {count} клиентов поставили вам 5 звёзд.',
      TOTAL: 'Из {count} оценки. | Из {count} оценок.',
    },
    SUMMARY: {
      LEAD: 'Итоги года',
      PER_DAY: 'Это примерно {count} в день',
      THANKS: 'Спасибо за каждый ответ, {name}.',
      THANKS_WITHOUT_NAME: 'Спасибо за каждый ответ.',
      SEE_YOU: 'Увидимся в {nextYear}.',
      SHARE_CTA: 'Поделиться годом',
      LABELS: {
        CONVERSATIONS: 'Диалоги',
        REPLIES: 'Отправлено ответов',
        PRIVATE_NOTES: 'Заметки',
        RESOLVED: 'Решено',
        BUSIEST_DAY: 'Самый загруженный день',
        FIRST_RESPONSE: 'Время первого ответа',
        CSAT: 'Оценка клиентов',
      },
    },
    NAVIGATION: {
      PREVIOUS: 'Назад',
      NEXT: 'Далее',
      SHARE: 'Поделиться',
      GO_TO_SLIDE: 'Перейти к слайду {number}',
    },
  },
};

const PORTUGUESE_MESSAGES = {
  YEAR_IN_REVIEW: {
    TITLE: 'Seu {year} em retrospectiva',
    CLOSE: 'Fechar',
    INTRO: {
      LEAD: 'Oi {name}, este é',
      LEAD_WITHOUT_NAME: 'Oi, este é',
      UNIT: 'o seu ano em retrospectiva',
      REMARK: 'Vamos relembrar o seu ano em conversas.',
    },
    CONVERSATIONS: {
      LEAD: 'Este ano, você recebeu',
      UNIT: 'conversa | conversas',
      REMARKS: {
        '0_50':
          'Toda caixa de entrada começa com uma primeira resposta. Você apareceu.',
        '50_100':
          'O suficiente para conhecer a maioria dos clientes pelo nome.',
        '100_500':
          'Uma caixa de entrada movimentada, e você manteve tudo andando.',
        '500_2000': 'O volume não parou de crescer. Você também não.',
        '2000_10000': 'São clientes de uma cidade pequena inteira.',
        '10000_PLUS': 'É uma cidade inteira batendo à sua porta.',
      },
    },
    REPLIES: {
      LEAD: 'Você enviou',
      UNIT: 'resposta | respostas',
      PER_DAY: 'Isso dá cerca de {count} por dia do ano.',
    },
    PRIVATE_NOTES: {
      LEAD: 'Nos bastidores, você deixou',
      UNIT: 'nota privada | notas privadas',
      REMARKS: {
        FEW: 'Cada uma poupou uma pergunta de um colega.',
        SOME: 'É muito contexto que sua equipe não precisou pedir.',
        MANY: 'Praticamente uma segunda caixa de entrada, escrita só para sua equipe.',
      },
    },
    RESOLVED: {
      LEAD: 'Você resolveu',
      REMARK: 'Cada uma é um cliente que saiu com uma resposta.',
    },
    BUSIEST_DAY: {
      LEAD: 'Seu dia mais movimentado foi',
      UNIT: '{count} conversa | {count} conversas',
      PEAK_HOUR: 'A maioria das suas respostas saiu por volta das {hour}.',
    },
    FIRST_RESPONSE: {
      LEAD: 'Os clientes tiveram sua resposta em',
      UNIT: '{unit} em média',
      UNITS: {
        SECONDS: 'segundo | segundos',
        MINUTES: 'minuto | minutos',
        HOURS: 'hora | horas',
        DAYS: 'dia | dias',
      },
      REMARKS: {
        UNDER_2_MINUTES: 'Mais rápido que a maioria das notificações.',
        UNDER_15_MINUTES: 'Os clientes mal tiveram tempo de esperar.',
        UNDER_2_HOURS: 'Um ritmo constante, com tempo para fazer certo.',
        LONGER: 'Você levou o tempo necessário para fazer certo.',
      },
    },
    CSAT: {
      LEAD: 'Os clientes avaliaram você com',
      UNIT: 'de 5',
      FIVE_STARS:
        '{count} cliente deu 5 estrelas. | {count} clientes deram 5 estrelas.',
      TOTAL: 'De {count} avaliação. | De {count} avaliações.',
    },
    SUMMARY: {
      LEAD: 'Assim termina',
      PER_DAY: 'Cerca de {count} por dia',
      THANKS: 'Obrigado por cada resposta, {name}.',
      THANKS_WITHOUT_NAME: 'Obrigado por cada resposta.',
      SEE_YOU: 'Até {nextYear}.',
      SHARE_CTA: 'Compartilhar meu ano',
      LABELS: {
        CONVERSATIONS: 'Conversas',
        REPLIES: 'Respostas enviadas',
        PRIVATE_NOTES: 'Notas privadas',
        RESOLVED: 'Resolvidas',
        BUSIEST_DAY: 'Dia mais movimentado',
        FIRST_RESPONSE: 'Tempo da primeira resposta',
        CSAT: 'Avaliação dos clientes',
      },
    },
    NAVIGATION: {
      PREVIOUS: 'Anterior',
      NEXT: 'Próximo',
      SHARE: 'Compartilhar',
      GO_TO_SLIDE: 'Ir para o slide {number}',
    },
  },
};

const LOCALE_CASES = [
  {
    key: 'arabic',
    label: 'Arabic, right to left',
    locale: 'ar',
    messages: ARABIC_MESSAGES,
    review: largestYear,
  },
  {
    key: 'russian',
    label: 'Russian',
    locale: 'ru',
    messages: RUSSIAN_MESSAGES,
    review: largestYear,
  },
  {
    key: 'portuguese',
    label: 'Portuguese (pt_BR)',
    locale: 'pt_BR',
    messages: PORTUGUESE_MESSAGES,
    review: heavyYear,
  },
];

const store = useStore();
const router = useRouter();
const { locale, mergeLocaleMessage } = useI18n();

LOCALE_CASES.forEach(reviewCase => {
  mergeLocaleMessage(reviewCase.locale, reviewCase.messages);
});

router.addRoute({
  path: '/app/accounts/:accountId/:rest(.*)*',
  component: { render: () => null },
});
router.push(`/app/accounts/${ACCOUNT_ID}/year-in-review`);

const setReview = (review, userLocale) => {
  store.commit('SET_CURRENT_USER', {
    id: 1,
    name: 'Sam Rivera',
    available_name: 'Sam Rivera',
    ui_settings: { [REVIEW_KEY]: review, locale: userLocale },
  });
};

setReview(busyYear, DEFAULT_LOCALE);

const activeCase = ref(null);

const isOpenIn = cases =>
  cases.some(reviewCase => reviewCase.key === activeCase.value?.key);

const open = reviewCase => {
  const caseLocale = reviewCase.locale || DEFAULT_LOCALE;
  locale.value = caseLocale;
  setReview(reviewCase.review, caseLocale);
  activeCase.value = reviewCase;
};

const close = () => {
  activeCase.value = null;
  locale.value = DEFAULT_LOCALE;
  setReview(busyYear, DEFAULT_LOCALE);
};
</script>

<template>
  <Story
    title="Components/YearInReview/Wrapped"
    :layout="{ type: 'grid', width: '320px' }"
  >
    <Variant title="Sidebar banner">
      <div class="w-64 py-2 bg-n-background">
        <YearInReviewBanner />
      </div>
    </Variant>

    <Variant title="Production percentiles">
      <div class="flex flex-col items-start gap-2 p-4">
        <Button
          v-for="reviewCase in PERCENTILE_CASES"
          :key="reviewCase.key"
          :label="reviewCase.label"
          sm
          @click="open(reviewCase)"
        />
      </div>
      <YearInReviewModal :show="isOpenIn(PERCENTILE_CASES)" @close="close" />
    </Variant>

    <Variant title="Missing data and hidden slides">
      <div class="flex flex-col items-start gap-2 p-4">
        <Button
          v-for="reviewCase in MISSING_DATA_CASES"
          :key="reviewCase.key"
          :label="reviewCase.label"
          sm
          @click="open(reviewCase)"
        />
      </div>
      <YearInReviewModal :show="isOpenIn(MISSING_DATA_CASES)" @close="close" />
    </Variant>

    <Variant title="Locales">
      <div class="flex flex-col items-start gap-2 p-4">
        <Button
          v-for="reviewCase in LOCALE_CASES"
          :key="reviewCase.key"
          :label="reviewCase.label"
          sm
          @click="open(reviewCase)"
        />
      </div>
      <YearInReviewModal :show="isOpenIn(LOCALE_CASES)" @close="close" />
    </Variant>
  </Story>
</template>
