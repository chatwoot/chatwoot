import { router, validateAuthenticateRoutePermission } from './index';
import store from '../store'; // This import will be mocked
import { vi } from 'vitest';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

// Mock the store module
vi.mock('../store', () => ({
  default: {
    getters: {
      isLoggedIn: false,
      getCurrentUser: {
        account_id: null,
        id: null,
        accounts: [],
      },
      'accounts/getAccount': () => ({}),
    },
    dispatch: vi.fn(() => Promise.resolve()),
  },
}));

describe('#validateAuthenticateRoutePermission', () => {
  let next;

  beforeEach(() => {
    next = vi.fn(); // Mock the next function
  });

  describe('when user is not logged in', () => {
    it('should redirect to login', () => {
      const to = { name: 'some-protected-route', params: { accountId: 1 } };

      // Mock the store to simulate user not logged in
      store.getters.isLoggedIn = false;

      // Mock window.location.assign
      const mockAssign = vi.fn();
      delete window.location;
      window.location = { assign: mockAssign };

      validateAuthenticateRoutePermission({ query: {}, ...to }, next);

      expect(mockAssign).toHaveBeenCalledWith('/app/login');
    });

    it('preserves Shopify App Pricing return parameters through login', () => {
      const to = {
        query: {
          plan_handle: 'growth',
          shop: 'store.myshopify.com',
        },
      };
      store.getters.isLoggedIn = false;
      const mockAssign = vi.fn();
      delete window.location;
      window.location = { assign: mockAssign };

      validateAuthenticateRoutePermission({ query: {}, ...to }, next);

      expect(mockAssign).toHaveBeenCalledWith(
        '/app/login?redirect_url=settings%2Fbilling%3Fplan_handle%3Dgrowth%26shop%3Dstore.myshopify.com'
      );
    });

    it('preserves the target account for a Shopify reinstall through login', () => {
      const to = {
        params: { accountId: 42 },
        query: { shop: 'store.myshopify.com' },
      };
      store.getters.isLoggedIn = false;
      const mockAssign = vi.fn();
      delete window.location;
      window.location = { assign: mockAssign };

      validateAuthenticateRoutePermission({ query: {}, ...to }, next);

      expect(mockAssign).toHaveBeenCalledWith(
        '/app/login?sso_account_id=42&redirect_url=settings%2Fbilling%3Fshop%3Dstore.myshopify.com'
      );
    });

    it('preserves the Shopify integration destination through login', () => {
      const to = {
        name: 'settings_integrations_shopify',
        params: { accountId: 42 },
      };
      store.getters.isLoggedIn = false;
      const mockAssign = vi.fn();
      delete window.location;
      window.location = { assign: mockAssign };

      validateAuthenticateRoutePermission({ query: {}, ...to }, next);

      expect(mockAssign).toHaveBeenCalledWith(
        '/app/login?sso_account_id=42&redirect_url=settings%2Fintegrations%2Fshopify'
      );
    });
  });

  describe('when user is logged in', () => {
    beforeEach(() => {
      // Mock the store's getter for a logged-in user
      store.getters.isLoggedIn = true;
      store.getters.getCurrentUser = {
        account_id: 1,
        id: 1,
        accounts: [
          {
            id: 1,
            role: 'agent',
            permissions: ['agent'],
            status: 'active',
          },
        ],
      };
    });

    describe('when opening a catalog install link', () => {
      it('moves it into the current account and keeps the source', async () => {
        const to = {
          name: 'captain_toolset_install_link',
          params: {},
          query: { source: 'chatwoot/tools/linear' },
        };

        await validateAuthenticateRoutePermission(to, next);

        expect(next).toHaveBeenCalledWith({
          name: 'captain_toolset_install',
          params: { accountId: 1 },
          query: { source: 'chatwoot/tools/linear' },
        });
      });
    });

    describe('when route is not accessible to current user', () => {
      it('should redirect to dashboard', async () => {
        const to = {
          name: 'general_settings_index',
          params: { accountId: 1 },
          meta: { permissions: ['administrator'] },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith('/app/accounts/1/dashboard');
      });
    });

    describe('when a Shopify custom role opens a disabled Help Center', () => {
      it.each([
        [[], {}, 'access-unavailable'],
        [['contact_manage'], { crm: true }, 'contacts'],
        [
          ['contact_manage', 'report_manage'],
          { reports: true },
          'reports/overview',
        ],
      ])(
        'redirects to an accessible page for permissions %j',
        async (permissions, features, path) => {
          store.getters.getCurrentUser.accounts[0] = {
            id: 1,
            role: 'agent',
            permissions: ['knowledge_base_manage', ...permissions],
            status: 'active',
            billing_provider: 'shopify',
          };
          const getAccount = vi
            .spyOn(store.getters, 'accounts/getAccount')
            .mockReturnValue({ features: { help_center: false, ...features } });
          const portal = router.resolve({
            name: 'portals_index',
            params: { accountId: 1, navigationPath: 'portals_articles_index' },
          });

          try {
            await validateAuthenticateRoutePermission(portal, next);
            expect(next).toHaveBeenCalledWith(`/app/accounts/1/${path}`);

            next.mockClear();
            const destination = router.resolve(`/app/accounts/1/${path}`);
            await validateAuthenticateRoutePermission(destination, next);
            expect(next).toHaveBeenCalledWith();
          } finally {
            getAccount.mockRestore();
          }
        }
      );
    });

    describe('when route is accessible to current user', () => {
      beforeEach(() => {
        // Adjust store getters to reflect the user has admin permissions
        store.getters.getCurrentUser = {
          account_id: 1,
          id: 1,
          accounts: [
            {
              id: 1,
              role: 'administrator',
              permissions: ['administrator'],
              status: 'active',
            },
          ],
        };
      });

      it('should go to the intended route', async () => {
        const to = {
          name: 'general_settings_index',
          params: { accountId: 1 },
          meta: { permissions: ['administrator'] },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith();
      });

      it.each([
        ['/app/accounts/1/captain/assistants', FEATURE_FLAGS.CAPTAIN, false],
        ['/app/accounts/1/settings/sla', FEATURE_FLAGS.SLA, false],
        ['/app/accounts/1/captain/assistants', FEATURE_FLAGS.CAPTAIN, true],
      ])(
        'checks access to %s against Shopify feature flags',
        async (path, flag, enabled) => {
          store.getters.getCurrentUser.accounts[0].billing_provider = 'shopify';
          const getAccount = vi
            .fn()
            .mockReturnValueOnce({})
            .mockReturnValue({
              features: { [flag]: enabled },
            });
          vi.spyOn(store.getters, 'accounts/getAccount').mockImplementation(
            getAccount
          );
          const to = router.resolve(path);

          try {
            await validateAuthenticateRoutePermission(to, next);
            expect(store.dispatch).toHaveBeenCalledWith('accounts/get', {
              accountId: 1,
              silent: true,
            });
            if (enabled) {
              expect(next).toHaveBeenCalledWith();
            } else {
              expect(next).toHaveBeenCalledWith('/app/accounts/1/dashboard');
            }
          } finally {
            vi.restoreAllMocks();
          }
        }
      );

      it('allows the Instagram onboarding callback route without dropping its pending connection', async () => {
        store.getters.getCurrentUser.accounts[0].onboarding_step =
          'inbox_setup';
        const callback = router.resolve(
          '/app/accounts/1/onboarding/inbox-setup?connection_token=pending-instagram-connection'
        );

        await validateAuthenticateRoutePermission(callback, next);

        expect(callback.name).toBe('onboarding_inbox_setup');
        expect(next).toHaveBeenCalledWith();
        expect(callback.query.connection_token).toBe(
          'pending-instagram-connection'
        );
      });

      it('redirects a pending Shopify account to billing before onboarding', async () => {
        store.getters.getCurrentUser.accounts[0] = {
          ...store.getters.getCurrentUser.accounts[0],
          onboarding_step: 'account_details',
          billing_provider: 'shopify',
          shopify_integration: true,
          subscription_status: 'pending',
          shopify_shop_domain: 'store.myshopify.com',
        };
        const to = {
          name: 'general_settings_index',
          params: { accountId: 1 },
          meta: { permissions: ['administrator'] },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith({
          path: '/app/accounts/1/settings/billing',
          query: {},
        });
      });

      it('preserves a Shopify pricing redirect for a pending account', async () => {
        store.getters.getCurrentUser.accounts[0] = {
          ...store.getters.getCurrentUser.accounts[0],
          billing_provider: 'shopify',
          shopify_integration: true,
          subscription_status: 'pending',
          shopify_shop_domain: 'store.myshopify.com',
        };
        const to = {
          query: {
            redirect_url:
              'settings/billing?plan_handle=growth&shop=store.myshopify.com',
          },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith(
          '/app/accounts/1/settings/billing?plan_handle=growth&shop=store.myshopify.com'
        );
      });

      it('routes a Shopify pricing redirect to the account connected to that shop', async () => {
        store.getters.getCurrentUser.accounts.push({
          id: 2,
          role: 'administrator',
          permissions: ['administrator'],
          status: 'active',
          billing_provider: 'shopify',
          shopify_integration: true,
          subscription_status: 'pending',
          shopify_shop_domain: 'second-store.myshopify.com',
        });
        const to = {
          query: {
            redirect_url:
              'settings/billing?plan_handle=growth&shop=second-store.myshopify.com',
          },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith(
          '/app/accounts/2/settings/billing?plan_handle=growth&shop=second-store.myshopify.com'
        );
      });

      it('does not route an unknown Shopify shop to the active account', async () => {
        store.getters.getCurrentUser.accounts[0] = {
          ...store.getters.getCurrentUser.accounts[0],
          shopify_shop_domain: 'first-store.myshopify.com',
        };
        const to = {
          query: {
            redirect_url:
              'settings/billing?plan_handle=growth&shop=unknown-store.myshopify.com',
          },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith('/app/accounts/1/dashboard');
      });

      it('allows a pending Shopify account to stay on billing', async () => {
        store.getters.getCurrentUser.accounts[0] = {
          ...store.getters.getCurrentUser.accounts[0],
          onboarding_step: 'account_details',
          billing_provider: 'shopify',
          shopify_integration: true,
          subscription_status: 'pending',
        };
        const to = {
          name: 'billing_settings_index',
          params: { accountId: 1 },
          meta: { permissions: ['administrator'] },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith();
      });

      it('routes an entitled Shopify account return to billing with its parameters', async () => {
        store.getters.getCurrentUser.accounts[0] = {
          ...store.getters.getCurrentUser.accounts[0],
          billing_provider: 'shopify',
          shopify_integration: true,
          subscription_status: 'active',
          shopify_shop_domain: 'store.myshopify.com',
        };
        const to = {
          params: {},
          query: {
            plan_handle: 'growth',
            shop: 'store.myshopify.com',
          },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith(
          '/app/accounts/1/settings/billing?plan_handle=growth&shop=store.myshopify.com'
        );
      });

      it('routes raw Shopify return parameters to the matching account', async () => {
        store.getters.getCurrentUser.accounts.push({
          id: 2,
          role: 'administrator',
          permissions: ['administrator'],
          status: 'active',
          billing_provider: 'shopify',
          shopify_integration: true,
          subscription_status: 'active',
          shopify_shop_domain: 'second-store.myshopify.com',
        });
        const to = {
          params: {},
          query: {
            plan_handle: 'growth',
            shop: 'second-store.myshopify.com',
          },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith(
          '/app/accounts/2/settings/billing?plan_handle=growth&shop=second-store.myshopify.com'
        );
      });

      it('does not use Shopify return parameters when the account gate is disabled', async () => {
        store.getters.getCurrentUser.accounts[0] = {
          ...store.getters.getCurrentUser.accounts[0],
          billing_provider: 'shopify',
          shopify_integration: false,
          subscription_status: 'active',
        };
        const to = {
          params: {},
          query: {
            plan_handle: 'growth',
            shop: 'store.myshopify.com',
          },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith('/app/accounts/1/dashboard');
      });
    });

    describe('when continuing a Shopify install from an existing session', () => {
      const pendingInstallRedirect =
        'settings/integrations/shopify?shopify_pending_install=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

      it('requires an explicit workspace choice', async () => {
        store.getters.getCurrentUser = {
          account_id: 1,
          id: 1,
          accounts: [
            { id: 1, role: 'agent', status: 'active' },
            { id: 2, role: 'administrator', status: 'active' },
          ],
        };
        const to = {
          query: { redirect_url: pendingInstallRedirect },
          params: {},
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith(
          `/app/shopify/select-account?${pendingInstallRedirect.split('?')[1]}`
        );
      });

      it('retains the token when no account can manage Shopify', async () => {
        const to = {
          query: { redirect_url: pendingInstallRedirect },
          params: {},
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith(
          `/app/shopify/select-account?${pendingInstallRedirect.split('?')[1]}`
        );
      });
    });
  });
});
