import arSA from 'date-fns/locale/ar-SA';
import bg from 'date-fns/locale/bg';
import ca from 'date-fns/locale/ca';
import cs from 'date-fns/locale/cs';
import da from 'date-fns/locale/da';
import de from 'date-fns/locale/de';
import el from 'date-fns/locale/el';
import es from 'date-fns/locale/es';
import et from 'date-fns/locale/et';
import faIR from 'date-fns/locale/fa-IR';
import fi from 'date-fns/locale/fi';
import fr from 'date-fns/locale/fr';
import he from 'date-fns/locale/he';
import hr from 'date-fns/locale/hr';
import hu from 'date-fns/locale/hu';
import icelandic from 'date-fns/locale/is';
import id from 'date-fns/locale/id';
import it from 'date-fns/locale/it';
import ja from 'date-fns/locale/ja';
import ko from 'date-fns/locale/ko';
import lt from 'date-fns/locale/lt';
import lv from 'date-fns/locale/lv';
import nb from 'date-fns/locale/nb';
import nl from 'date-fns/locale/nl';
import pl from 'date-fns/locale/pl';
import pt from 'date-fns/locale/pt';
import ptBR from 'date-fns/locale/pt-BR';
import ro from 'date-fns/locale/ro';
import ru from 'date-fns/locale/ru';
import sk from 'date-fns/locale/sk';
import sl from 'date-fns/locale/sl';
import sr from 'date-fns/locale/sr';
import sv from 'date-fns/locale/sv';
import ta from 'date-fns/locale/ta';
import th from 'date-fns/locale/th';
import tr from 'date-fns/locale/tr';
import uk from 'date-fns/locale/uk';
import uz from 'date-fns/locale/uz';
import vi from 'date-fns/locale/vi';
import zhCN from 'date-fns/locale/zh-CN';
import zhTW from 'date-fns/locale/zh-TW';

// Keys are the dashboard locale codes from config/initializers/languages.rb.
// English is omitted so formatting stays on date-fns' default en-US locale.
const DATE_FNS_LOCALES = {
  ar: arSA,
  bg,
  ca,
  cs,
  da,
  de,
  el,
  es,
  et,
  fa: faIR,
  fi,
  fr,
  he,
  hr,
  hu,
  id,
  is: icelandic,
  it,
  ja,
  ko,
  lt,
  lv,
  nl,
  no: nb,
  pl,
  pt,
  pt_BR: ptBR,
  ro,
  ru,
  sk,
  sl,
  sr,
  sv,
  ta,
  th,
  tr,
  uk,
  uz,
  vi,
  zh_CN: zhCN,
  zh_TW: zhTW,
};

export const dateFnsLocaleFor = locale => {
  if (!locale) return undefined;

  const normalized = String(locale).replace(/-/g, '_');
  if (normalized === 'en' || normalized.startsWith('en_')) return undefined;

  return (
    DATE_FNS_LOCALES[normalized] || DATE_FNS_LOCALES[normalized.split('_')[0]]
  );
};
