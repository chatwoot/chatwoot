<script setup>
import BaseTableCell from './BaseTableCell.vue';
import Button from 'dashboard/components-next/button/Button.vue';

const agents = [
  { id: 1, name: 'Odalys Brennecke', role: 'Administrator', open: 14 },
  { id: 2, name: 'Tobias Lindqvist', role: 'Agent', open: 32 },
  { id: 3, name: 'Marguerite Oyelaran', role: 'Agent', open: 8 },
];
</script>

<template>
  <Story
    title="Components/BaseTableCell"
    :layout="{ type: 'grid', width: '640px' }"
  >
    <Variant title="Start, center and end">
      <div class="p-4 bg-n-background">
        <table class="w-full">
          <tbody>
            <tr
              v-for="agent in agents"
              :key="agent.id"
              class="border-b border-n-weak"
            >
              <BaseTableCell>
                <span class="text-n-slate-12">{{ agent.name }}</span>
              </BaseTableCell>
              <BaseTableCell align="center">
                <span class="text-n-slate-11">{{ agent.role }}</span>
              </BaseTableCell>
              <BaseTableCell align="end" class="tabular-nums text-n-slate-12">
                {{ agent.open }}
              </BaseTableCell>
            </tr>
          </tbody>
        </table>
      </div>
    </Variant>

    <Variant title="With actions">
      <div class="p-4 bg-n-background">
        <table class="w-full">
          <tbody>
            <tr>
              <BaseTableCell>
                <span class="text-n-slate-12">{{ agents[0].name }}</span>
              </BaseTableCell>
              <BaseTableCell align="end" class="w-24">
                <div class="flex justify-end gap-3">
                  <Button icon="i-woot-edit-pen" slate sm />
                  <Button icon="i-woot-bin" slate sm />
                </div>
              </BaseTableCell>
            </tr>
          </tbody>
        </table>
      </div>
    </Variant>
  </Story>
</template>
