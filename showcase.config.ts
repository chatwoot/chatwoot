import { fileURLToPath } from 'node:url';
import { defineConfig } from '@chatwoot/showcase';

const COMPONENTS_NEXT = 'dashboard/components-next/';

const PRODUCT_AREAS = [
  {
    title: 'Announcements',
    folders: [
      'changelog-card',
      'feature-announcement',
      'feature-spotlight',
      'year-in-review',
    ],
  },
  { title: 'Assignment Policy', folders: ['AssignmentPolicy'] },
  { title: 'Calls', folders: ['call', 'Calls'] },
  { title: 'Campaigns', folders: ['Campaigns'] },
  { title: 'Captain', folders: ['captain'] },
  { title: 'Companies', folders: ['Companies'] },
  { title: 'Contacts', folders: ['Contacts', 'social-profiles'] },
  {
    title: 'Conversation',
    folders: [
      'Conversation',
      'ConversationWorkflow',
      'NewConversation',
      'SharedAttachments',
    ],
  },
  { title: 'Copilot', folders: ['copilot'] },
  { title: 'Custom Attributes', folders: ['CustomAttributes'] },
  { title: 'Filter', folders: ['filter'] },
  { title: 'Help Center', folders: ['HelpCenter'] },
  { title: 'Message', folders: ['message'] },
  { title: 'Settings', folders: ['Settings', 'Inbox', 'integration-card'] },
  { title: 'Sidebar', folders: ['sidebar'] },
  {
    title: 'Templates',
    folders: ['template-preview', 'content-templates', 'whatsapp'],
  },
];

const isInFolders = (path, folders) =>
  folders.some(folder => path.startsWith(`${COMPONENTS_NEXT}${folder}/`));

const productFolders = PRODUCT_AREAS.flatMap(area => area.folders);

export default defineConfig({
  root: 'app/javascript',
  components: ['dashboard/components-next/**/*.vue'],
  treeBy: 'folder',
  title: '@chatwoot/design',
  port: 6179,
  accent: '#1F93FF',
  logo: {
    light: 'design-system/images/logo.png',
    dark: 'design-system/images/logo-dark.png',
  },
  ignoreVitePlugins: ['vite-plugin-ruby'],
  vite: {
    publicDir: fileURLToPath(new URL('./public', import.meta.url)),
    build: { copyPublicDir: false },
  },
  defaultLayout: { type: 'grid', width: '80%' },
  groups: [
    {
      id: 'components',
      title: 'Components',
      include: ({ path }) =>
        path.startsWith(COMPONENTS_NEXT) && !isInFolders(path, productFolders),
    },
    ...PRODUCT_AREAS.map(({ title, folders }) => ({
      id: title.toLowerCase().replace(/ /g, '-'),
      title,
      include: ({ path }) => isInFolders(path, folders),
    })),
    { id: 'more', title: 'More', include: () => true },
  ],
});
