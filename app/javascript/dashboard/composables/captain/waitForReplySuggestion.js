import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { CAPTAIN_ERROR_TYPES } from 'dashboard/composables/captain/constants';

export const REPLY_SUGGESTION_TIMEOUT_MS = 90000;
export const REPLY_SUGGESTION_TIMEOUT_ERROR = 'ReplySuggestionTimeout';
export const REPLY_SUGGESTION_DISCONNECTED_ERROR =
  'ReplySuggestionDisconnected';

const namedError = name => {
  const error = new Error(name);
  error.name = name;
  return error;
};

export function createReplySuggestionWaiter({
  conversationId,
  signal,
  timeoutMs = REPLY_SUGGESTION_TIMEOUT_MS,
}) {
  const bufferedEvents = [];
  let targetRequestId = null;
  let disconnected = false;
  let settled = false;
  let resolveWait = null;
  let rejectWait = null;
  let timeoutId = null;
  let onResponse;
  let onDisconnect;
  let onAbort;

  const dispose = () => {
    settled = true;
    clearTimeout(timeoutId);
    emitter.off(BUS_EVENTS.CAPTAIN_REPLY_SUGGESTION_READY, onResponse);
    emitter.off(BUS_EVENTS.WEBSOCKET_DISCONNECT, onDisconnect);
    signal?.removeEventListener('abort', onAbort);
  };

  onResponse = data => {
    if (settled || data.conversation_id !== conversationId) return;

    if (targetRequestId === null) {
      bufferedEvents.push(data);
      return;
    }

    if (data.request_id !== targetRequestId) return;

    dispose();
    resolveWait(data);
  };

  onDisconnect = () => {
    if (settled) return;

    disconnected = true;
    if (rejectWait) {
      dispose();
      rejectWait(namedError(REPLY_SUGGESTION_DISCONNECTED_ERROR));
    }
  };

  onAbort = () => {
    if (settled) return;

    const reject = rejectWait;
    dispose();
    if (reject) {
      reject(namedError(CAPTAIN_ERROR_TYPES.ABORT_ERROR));
    }
  };

  if (!signal?.aborted) {
    emitter.on(BUS_EVENTS.CAPTAIN_REPLY_SUGGESTION_READY, onResponse);
    emitter.on(BUS_EVENTS.WEBSOCKET_DISCONNECT, onDisconnect);
    signal?.addEventListener('abort', onAbort);
  }

  const waitFor = requestId =>
    new Promise((resolve, reject) => {
      if (signal?.aborted) {
        dispose();
        reject(namedError(CAPTAIN_ERROR_TYPES.ABORT_ERROR));
        return;
      }

      const buffered = bufferedEvents.find(
        event => event.request_id === requestId
      );
      if (buffered) {
        dispose();
        resolve(buffered);
        return;
      }

      if (disconnected) {
        dispose();
        reject(namedError(REPLY_SUGGESTION_DISCONNECTED_ERROR));
        return;
      }

      targetRequestId = requestId;
      resolveWait = resolve;
      rejectWait = reject;
      timeoutId = setTimeout(() => {
        dispose();
        reject(namedError(REPLY_SUGGESTION_TIMEOUT_ERROR));
      }, timeoutMs);
    });

  return { waitFor, dispose };
}

export function waitForReplySuggestion({
  requestId,
  conversationId,
  signal,
  timeoutMs = REPLY_SUGGESTION_TIMEOUT_MS,
}) {
  return createReplySuggestionWaiter({
    conversationId,
    signal,
    timeoutMs,
  }).waitFor(requestId);
}
