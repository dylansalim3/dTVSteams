import { describe, expect, it } from "vitest";
import { latestHistoryPerShowGrouped, UnifiedHistoryEntry } from "../src/react/mediaLibrary.js";

function rec(partial: Partial<UnifiedHistoryEntry> & { episodeId: string; source: UnifiedHistoryEntry["source"]; updatedAt: number }): UnifiedHistoryEntry {
  return {
    partIndex: 0,
    partLabel: "Part 1",
    currentTime: 0,
    duration: 600,
    percentage: 0,
    completed: false,
    title: partial.episodeId,
    showName: "",
    posterUrl: "",
    ...partial,
  } as UnifiedHistoryEntry;
}

describe("latestHistoryPerShowGrouped", () => {
  it("merges multiple parts of the same show item into one (latest) entry", () => {
    const history = [
      rec({ episodeId: "dbku_1", source: "duboku", updatedAt: 100, partLabel: "Part 1" }),
      rec({ episodeId: "dbku_1", source: "duboku", updatedAt: 300, partLabel: "Part 2" }),
    ];
    const merged = latestHistoryPerShowGrouped(history);
    expect(merged).toHaveLength(1);
    expect(merged[0].partLabel).toBe("Part 2");
    expect(merged[0].updatedAt).toBe(300);
  });

  it("keeps the same show item from different sources separate", () => {
    const history = [
      rec({ episodeId: "show_x", source: "duboku", updatedAt: 100 }),
      rec({ episodeId: "show_x", source: "kubb", updatedAt: 200 }),
    ];
    const merged = latestHistoryPerShowGrouped(history);
    expect(merged).toHaveLength(2);
    // Order-independent identity: one duboku, one kubb.
    const sources = merged.map((m) => m.source).sort();
    expect(sources).toEqual(["duboku", "kubb"]);
  });

  it("orders the merged list by latest watch time, newest first", () => {
    const history = [
      rec({ episodeId: "old", source: "duboku", updatedAt: 100 }),
      rec({ episodeId: "newest", source: "kkys20", updatedAt: 900 }),
      rec({ episodeId: "old", source: "duboku", updatedAt: 500 }), // newer part of "old"
      rec({ episodeId: "mid", source: "huarenok", updatedAt: 400 }),
    ];
    const merged = latestHistoryPerShowGrouped(history);
    expect(merged.map((m) => m.episodeId)).toEqual(["newest", "old", "mid"]);
  });

  it("returns an empty list for no history", () => {
    expect(latestHistoryPerShowGrouped([])).toEqual([]);
  });
});
