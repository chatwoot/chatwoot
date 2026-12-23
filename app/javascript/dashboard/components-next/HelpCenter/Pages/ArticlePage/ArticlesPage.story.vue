<script setup>
import ArticlesPage from './ArticlesPage.vue';

const articles = [
  {
    id: 1,
    title: "How to get an SSL certificate for your Help Center's custom domain",
    status: 'draft',
    updatedAt: 1729048936,
    author: { name: 'Michael' },
    category: { id: 1 },
    views: 3400,
  },
  {
    id: 2,
    title: 'Setting up your first Help Center portal',
    status: '',
    updatedAt: 1729048936,
    author: { name: 'John' },
    category: { id: 2 },
    views: 400,
  },
  {
    id: 3,
    title: 'Best practices for organizing your Help Center content',
    status: 'archived',
    updatedAt: 1729048936,
    author: { name: 'Fernando' },
    category: { id: 3 },
    views: 400,
  },
  {
    id: 4,
    title: 'Customizing the appearance of your Help Center',
    status: '',
    updatedAt: 1729048936,
    author: { name: 'Jane' },
    category: { id: 3 },
    views: 400,
  },
  {
    id: 5,
    title: 'Best practices for organizing your Help Center content',
    status: 'archived',
    updatedAt: 1729048936,
    author: { name: 'Fernando' },
    category: { id: 3 },
    views: 400,
  },
  {
    id: 6,
    title: 'Customizing the appearance of your Help Center',
    status: '',
    updatedAt: 1729048936,
    author: { name: 'Jane' },
    category: { id: 3 },
    views: 400,
  },
  {
    id: 7,
    title: 'Best practices for organizing your Help Center content',
    status: 'archived',
    updatedAt: 1729048936,
    author: { name: 'Fernando' },
    category: { id: 3 },
    views: 400,
  },
];

const meta = {
  allArticlesCount: 7,
  articlesCount: 7,
  draftArticlesCount: 1,
  archivedArticlesCount: 3,
  currentPage: 1,
};
</script>

<template>
  <Story title="Pages/HelpCenter/ArticlesPage" :layout="{ type: 'single' }">
    <Variant title="All Articles">
      <div class="w-full min-h-screen bg-n-background">
        <ArticlesPage
          :articles="articles"
          :categories="[]"
          :allowed-locales="[]"
          portal-name="Chatwoot Help Center"
          :meta="meta"
          :filters="{}"
        />
      </div>
    </Variant>
  </Story>
</template>
