// @vitest-environment jsdom
import { act, cleanup, render } from '@testing-library/react';
import { afterEach, expect, it, vi } from 'vitest';

vi.mock('../services/androidBridge', () => ({ prahaRpc: vi.fn() }));

import { prahaRpc } from '../services/androidBridge';
import TelegramAccount from '../components/TelegramAccount';

afterEach(() => {
  cleanup();
  vi.mocked(prahaRpc).mockReset();
  vi.useRealTimers();
});

it('stops polling once Telegram reports this device cannot run it', async () => {
  vi.useFakeTimers();
  vi.mocked(prahaRpc).mockResolvedValue({ state: 'unsupported' });
  render(<TelegramAccount profileId="p1" />);
  await act(async () => { await Promise.resolve(); });
  expect(prahaRpc).toHaveBeenCalledTimes(1);
  await act(async () => { vi.advanceTimersByTime(5000); });
  expect(prahaRpc).toHaveBeenCalledTimes(1);
});

it('keeps polling while the sign-in flow is in progress', async () => {
  vi.useFakeTimers();
  vi.mocked(prahaRpc).mockResolvedValue({ state: 'starting' });
  render(<TelegramAccount profileId="p1" />);
  await act(async () => { await Promise.resolve(); });
  expect(prahaRpc).toHaveBeenCalledTimes(1);
  await act(async () => { vi.advanceTimersByTime(1300); });
  await act(async () => { await Promise.resolve(); });
  expect(prahaRpc).toHaveBeenCalledTimes(2);
});
