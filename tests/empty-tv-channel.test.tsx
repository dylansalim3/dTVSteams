// @vitest-environment jsdom
import React from "react";
import { afterEach, beforeEach, expect, it, vi } from "vitest";
import { cleanup, render, screen, waitFor } from "@testing-library/react";
import { App } from "../src/react/demo.js";

beforeEach(() => {
  localStorage.clear();
  sessionStorage.clear();
  window.history.replaceState({}, "", "/shows/queen");
  window.scrollTo = vi.fn();
  globalThis.ResizeObserver = class {
    observe() {}
    unobserve() {}
    disconnect() {}
  } as unknown as typeof ResizeObserver;
});

afterEach(() => { cleanup(); vi.unstubAllGlobals(); });

it("renders a new channel while its episode feed fails without an offline fallback", async () => {
  vi.stubGlobal("fetch", vi.fn(async () => new Response("unavailable", { status: 503 })));
  render(<App />);
  await waitFor(() => expect(screen.getByText(/暫時無法連線至遠端目錄/)).toBeTruthy());
  expect(screen.getAllByText("女人我最大").length).toBeGreaterThan(0);
});
