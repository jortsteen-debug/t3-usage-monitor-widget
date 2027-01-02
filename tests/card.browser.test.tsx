// Clicks through the card in a real browser with T3 Code's own fake server. Run it with tests/run.sh.
import type * as Context from "effect/Context";
import * as Effect from "effect/Effect";
import { expect, it, vi } from "vite-plus/test";
import { page } from "vite-plus/test/browser";
import "~/index.css";
import "~/components/ChatView";
import {
  CLAUDE_PROVIDER,
  CODEX_PROVIDER,
  ENVIRONMENT_ID,
  answerRpc,
  installFakeEnvironment,
  threadWithHistory,
  type FakeDriver,
} from "../../../test/fakeEnvironment";
import { openApp } from "../../../test/openApp";

vi.mock("../../../../../packages/client-runtime/src/connection/driver.ts", async (importOriginal) => {
  const [actual, { fakeDriver }, Layer] = await Promise.all([
    importOriginal<{ readonly ConnectionDriver: Context.Key<unknown, FakeDriver> }>(),
    import("../../../test/fakeEnvironment"),
    import("effect/Layer"),
  ]);
  return { ...actual, layer: Layer.succeed(actual.ConnectionDriver, fakeDriver) };
});

const HOUR = 60;
const DAY = 24 * HOUR;
/** `reset` is in minutes from now; null is a window that has not started. */
const limit = (id: string, kind: string, label: string, usedPercent: number, reset: number | null) => ({
  id,
  kind,
  label,
  usedPercent,
  windowDurationMins: kind === "session" ? 5 * HOUR : 7 * DAY,
  ...(reset === null ? {} : { resetsAt: new Date(Date.now() + reset * 60_000).toISOString() }),
});
const session = (used: number, reset: number | null) => limit("five_hour", "session", "Session", used, reset);
const weekly = (used: number, reset = 2 * DAY + 30) =>
  limit("seven_day", "weekly", "Weekly", used, reset);
const fable = (used: number) => limit("seven_day_fable", "weekly", "Fable", used, 2 * DAY + 30);

const time = expect.stringMatching(/\d(m|h|d)/);
const cases = [
  {
    name: "shows the 5-hour limit in both views when the weekly one is fuller",
    limits: [session(12, 125), weekly(88), fable(40)],
    full: [["12%", "88%", "40%"], [time, time, time], ["88%", "88%", "40%"]],
    compact: [["5h12%"], [expect.stringMatching(/^5h\dh/)], ["7d88%"]],
  },
  {
    name: "shows a dash before the 5-hour window starts",
    limits: [session(0, null), weekly(30)],
    full: [["0%", "30%"], ["–", time], ["30%", "30%"]],
    compact: [["5h0%"], ["5h–"], ["7d30%"]],
  },
  {
    name: "reads the limits again when the 5-hour window has ended",
    limits: [session(91, -10), weekly(30)],
    full: [["91%", "30%"], ["now", time], ["30%", "30%"]],
    compact: [["5h91%"], ["5hnow"], ["7d30%"]],
    readsAgain: true,
  },
  {
    name: "keeps three run-out warnings inside the card",
    limits: [session(80, 120), weekly(85), fable(90)],
    full: [["80%", "85%", "90%"], [time, time, time], ["85%", "85%", "90%"]],
    compact: [["5h80%"], [expect.stringMatching(/^5h\dh|^5h\d+m/)], ["7d85%"]],
  },
];

const forecasts = [
  {
    name: "stripes run to where the pace ends, without a warning for the last minutes",
    limits: [session(29, 215), weekly(35, 47 * HOUR)],
    stripes: [100, 49],
    warning: false,
  },
  {
    name: "warns when the limit runs out well before the reset",
    limits: [session(35, 215), weekly(0)],
    stripes: [100, null],
    warning: true,
  },
  {
    name: "makes no forecast right after a reset",
    limits: [session(5, 290), weekly(3, 7 * DAY - 300)],
    stripes: [null, null],
    warning: false,
  },
];

/** Opens the app with these Claude limits and hands over the card. */
async function withCard(
  limits: unknown[],
  check: (card: HTMLElement, reads: readonly unknown[]) => Promise<void> | void,
) {
    localStorage.clear();
    const provider = (base: object, windows: unknown[]) => ({
      ...base,
      usageLimits: { checkedAt: new Date().toISOString(), windows },
    });
    using _env = installFakeEnvironment([threadWithHistory("thread-a", 1)], {
      providers: [provider(CODEX_PROVIDER, []), provider(CLAUDE_PROVIDER, limits)],
    } as never);
    const reads: unknown[] = [];
    using _refresh = answerRpc("server.refreshProviders", ((input: { limitsOnly?: boolean }) => {
      if (input.limitsOnly) reads.push(input);
      return Effect.succeed({ providers: [] });
    }) as never);
    await page.viewport(1100, 900);
    await using _app = await openApp(`/${ENVIRONMENT_ID}/thread-a`);
    const card = await vi.waitFor(
      () => {
        const found = document.querySelector<HTMLElement>("[data-usage-glass]");
        expect(found?.textContent).toContain("Claude");
        return found!;
      },
      { timeout: 20_000 },
    );

    await check(card, reads);
}

for (const { name, limits, stripes, warning } of forecasts) {
  it(name, { timeout: 40_000 }, () =>
    withCard(limits, (card) => {
      const shown = [...card.querySelectorAll<HTMLElement>(".usage-glass-track")].map((track) => {
        const stripe = [...track.children].find((part) =>
          (part as HTMLElement).style.backgroundImage.includes("repeating"),
        ) as HTMLElement | undefined;
        return stripe ? Math.round(Number.parseFloat(stripe.style.width)) : null;
      });
      expect(shown).toEqual(stripes);
      expect(card.textContent?.includes("runs out")).toBe(warning);
      expect(card.textContent).not.toContain("blocked");
    }),
  );
}

for (const { name, limits, full, compact, readsAgain = false } of cases) {
  it(name, { timeout: 40_000 }, () => withCard(limits, async (card, reads) => {
    const edge = card.getBoundingClientRect().right + 0.5;
    for (const element of card.querySelectorAll<HTMLElement>("span, button")) {
      expect(element.getBoundingClientRect().right, element.textContent ?? "").toBeLessThanOrEqual(edge);
    }

    const buttons = () => [...card.querySelectorAll<HTMLElement>('button[aria-label*=". Click"]')];
    const clickThrough = async (expected: readonly unknown[], read: (button: HTMLElement) => string) => {
      for (const values of expected) {
        await vi.waitFor(() => expect(buttons().map(read)).toEqual(values));
        buttons()[0]!.click();
      }
    };
    await clickThrough(full, (button) => button.textContent ?? "");
    card.querySelector<HTMLElement>('[aria-label="Compact view"]')!.click();
    await vi.waitFor(() => expect(card.querySelector('[aria-label="Detailed view"]')).not.toBeNull());
    await clickThrough(compact, (button) => button.parentElement?.textContent ?? "");
    expect(reads.length > 0).toBe(readsAgain);
  }));
}
