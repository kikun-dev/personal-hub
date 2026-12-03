import type { CreateReleaseInput } from "@/types/release";
import type { ValidationError } from "@/types/errors";
import { RELEASE_TYPES } from "@/types/release";
import { isValidDateString, isValidUuid } from "@/lib/validation";
import { isReleaseArtworkPath } from "@/lib/releaseImage";

function isReleaseType(value: string): boolean {
  return (RELEASE_TYPES as readonly string[]).includes(value);
}

export function validateRelease(input: CreateReleaseInput): ValidationError[] {
  const errors: ValidationError[] = [];

  if (!input.title.trim()) {
    errors.push({ field: "title", message: "タイトルを入力してください" });
  } else if (input.title.length > 200) {
    errors.push({ field: "title", message: "タイトルは200文字以内で入力してください" });
  }

  if (!input.groupId) {
    errors.push({ field: "groupId", message: "グループを選択してください" });
  }

  if (!input.releaseType) {
    errors.push({ field: "releaseType", message: "リリースタイプを選択してください" });
  } else if (!isReleaseType(input.releaseType)) {
    errors.push({ field: "releaseType", message: "無効なリリースタイプです" });
  }

  if (input.releaseType === "single" || input.releaseType === "album") {
    if (!input.numbering) {
      errors.push({
        field: "numbering",
        message: "シングル/アルバムではナンバリングを入力してください",
      });
    } else {
      const numbering = Number(input.numbering);
      if (!Number.isInteger(numbering) || numbering <= 0) {
        errors.push({
          field: "numbering",
          message: "ナンバリングは1以上の整数で入力してください",
        });
      }
    }
  } else if (input.numbering) {
    errors.push({
      field: "numbering",
      message: "このリリースタイプではナンバリングを入力できません",
    });
  }

  if (input.releaseDate && !isValidDateString(input.releaseDate)) {
    errors.push({ field: "releaseDate", message: "リリース日はYYYY-MM-DD形式で入力してください" });
  }

  if (input.artworkPath && !isReleaseArtworkPath(input.artworkPath)) {
    errors.push({
      field: "artworkPath",
      message: "アートワークはreleases/配下のStorage object path形式で入力してください",
    });
  }

  if (input.artworkPath.length > 500) {
    errors.push({ field: "artworkPath", message: "アートワークは500文字以内で入力してください" });
  }

  if (input.artworkPersonName.length > 100) {
    errors.push({
      field: "artworkPersonName",
      message: "アートワーク担当者名は100文字以内で入力してください",
    });
  }

  if (input.artworkPath && !input.artworkPersonName.trim()) {
    errors.push({
      field: "artworkPersonName",
      message: "アートワーク画像を設定する場合は担当者を入力してください",
    });
  }

  if (!input.artworkPath && input.artworkPersonName.trim()) {
    errors.push({
      field: "artworkPath",
      message: "アートワーク担当者を設定する場合は画像を設定してください",
    });
  }

  const bonusIds = new Set<string>();
  for (let i = 0; i < input.bonusVideos.length; i++) {
    const bonus = input.bonusVideos[i];
    if (bonus.id !== undefined && bonus.id !== null) {
      if (typeof bonus.id !== "string" || !isValidUuid(bonus.id) || bonusIds.has(bonus.id.toLowerCase())) {
        errors.push({ field: "_form", message: "特典映像IDが無効か重複しています" });
      } else {
        bonusIds.add(bonus.id.toLowerCase());
      }
    }
    if (!bonus.edition.trim()) {
      errors.push({
        field: `bonusVideos.${i}.edition`,
        message: "版種を入力してください",
      });
    } else if (bonus.edition.length > 100) {
      errors.push({
        field: `bonusVideos.${i}.edition`,
        message: "版種は100文字以内で入力してください",
      });
    }

    if (!bonus.title.trim()) {
      errors.push({
        field: `bonusVideos.${i}.title`,
        message: "特典映像タイトルを入力してください",
      });
    } else if (bonus.title.length > 200) {
      errors.push({
        field: `bonusVideos.${i}.title`,
        message: "特典映像タイトルは200文字以内で入力してください",
      });
    }

    if (bonus.description.length > 1000) {
      errors.push({
        field: `bonusVideos.${i}.description`,
        message: "説明は1000文字以内で入力してください",
      });
    }
  }

  const seenMemberIds = new Set<string>();
  for (const memberId of input.participantMemberIds) {
    if (seenMemberIds.has(memberId)) {
      errors.push({
        field: "participantMemberIds",
        message: "同じ参加メンバーが重複しています",
      });
      break;
    }
    seenMemberIds.add(memberId);
  }

  // 選抜ポジション overlay（福神/休業中）：シングルのみ・参加メンバー限定・重複なし
  const participantMemberIdSet = new Set(input.participantMemberIds);
  const seenPositionMemberIds = new Set<string>();
  for (const position of input.memberPositions) {
    if (!position.isFrontSpecial && !position.isHiatus) continue; // 空は保存対象外

    if (input.releaseType !== "single") {
      errors.push({
        field: "memberPositions",
        message: "選抜ポジションはシングルでのみ設定できます",
      });
      break;
    }
    if (!participantMemberIdSet.has(position.memberId)) {
      errors.push({
        field: "memberPositions",
        message: "選抜ポジションは参加メンバーにのみ設定できます",
      });
      break;
    }
    if (seenPositionMemberIds.has(position.memberId)) {
      errors.push({
        field: "memberPositions",
        message: "同じメンバーの選抜ポジションが重複しています",
      });
      break;
    }
    seenPositionMemberIds.add(position.memberId);

    // 休業中＝出演していない想定。福神（=選抜の前方）とは併存しない。
    if (position.isFrontSpecial && position.isHiatus) {
      errors.push({
        field: "memberPositions",
        message: "休業中のメンバーに福神は設定できません",
      });
      break;
    }
  }

  const seenTrackIds = new Set<string>();
  const seenTrackNumbers = new Set<number>();

  for (let i = 0; i < input.trackLinks.length; i++) {
    const trackLink = input.trackLinks[i];

    if (!trackLink.trackId) {
      errors.push({
        field: `trackLinks.${i}.trackId`,
        message: "楽曲を選択してください",
      });
    } else if (seenTrackIds.has(trackLink.trackId)) {
      errors.push({
        field: "trackLinks",
        message: "同じ楽曲を重複して設定することはできません",
      });
    }
    seenTrackIds.add(trackLink.trackId);

    const trackNumber = Number(trackLink.trackNumber);
    if (!Number.isInteger(trackNumber) || trackNumber <= 0) {
      errors.push({
        field: `trackLinks.${i}.trackNumber`,
        message: "曲順は1以上の整数で入力してください",
      });
    } else if (seenTrackNumbers.has(trackNumber)) {
      errors.push({
        field: "trackLinks",
        message: "同じ曲順を重複して設定することはできません",
      });
    }
    seenTrackNumbers.add(trackNumber);
  }

  return errors;
}
