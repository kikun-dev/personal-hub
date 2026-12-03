import type { SnsType } from "@/lib/constants";
import type { Group } from "@/types/group";

export type Member = {
  id: string;
  nameJa: string;
  nameKana: string;
  nameEn: string | null;
  dateOfBirth: string | null;
  zodiac: string | null;
  bloodType: string | null;
  callName: string | null;
  penlightColor1: string | null;
  penlightColor2: string | null;
  heightCm: number | null;
  hometown: string | null;
  memo: string | null;
  imageUrl: string | null;
  blogUrl: string | null;
  blogHashtag: string | null;
  talkAppName: string | null;
  talkAppUrl: string | null;
  talkAppHashtag: string | null;
};

export type MemberGroup = {
  id: string;
  groupId: string;
  groupNameJa: string;
  groupColor: string;
  generation: string | null;
  joinedAt: string | null;
  graduatedAt: string | null;
};

export type MemberWithGroups = Member & {
  groups: MemberGroup[];
  sns: MemberSns[];
};

export type MemberListItem = Pick<
  Member,
  "id" | "imageUrl" | "nameJa" | "nameKana"
> & {
  groups: MemberGroup[];
};

export type MemberSection = {
  group: Group | null;
  members: MemberListItem[];
};

export type MemberOption = {
  id: string;
  nameJa: string;
  groupIds: string[];
  groupNames: string[];
  groupGenerations: Array<{
    groupId: string;
    generation: string | null;
  }>;
  isActive: boolean;
};

// #424: オリメン反映の在籍判定専用の軽量DTO。
// MemberOption は管理フォーム全般の候補マスタとして広く使われるため広げず、
// この用途だけの最小項目を別に持つ（rules/sakalog.md の候補マスタ分離方針）。
// orbit_member_groups は (member_id, group_id) が UNIQUE のため、
// 1グループにつきメンバーごとに高々1件になる。
export type MemberMembershipPeriod = {
  memberId: string;
  joinedAt: string | null;
  graduatedAt: string | null;
};

export type MemberSns = {
  id: string;
  snsType: SnsType;
  displayName: string;
  url: string;
  hashtag: string;
  sortOrder: number;
};

export type MemberHistory = {
  id: string;
  date: string;
  event: string;
  note: string;
};

export type BirthdayMember = {
  id: string;
  nameJa: string;
  dateOfBirth: string;
  groupNames: string[];
};

export type CreateMemberInput = {
  nameJa: string;
  nameKana: string;
  nameEn: string;
  dateOfBirth: string;
  zodiac?: string;
  bloodType: string;
  callName: string;
  penlightColor1: string;
  penlightColor2: string;
  heightCm: string;
  hometown: string;
  imageUrl: string;
  blogUrl: string;
  blogHashtag: string;
  talkAppName: string;
  talkAppUrl: string;
  talkAppHashtag: string;
  memo: string;
  groups: CreateMemberGroupInput[];
  sns: CreateMemberSnsInput[];
};

export type CreateMemberGroupInput = {
  groupId: string;
  generation: string;
  joinedAt: string;
  graduatedAt: string;
};

export type CreateMemberSnsInput = {
  id?: string;
  snsType: SnsType;
  displayName: string;
  url: string;
  hashtag: string;
};

export type UpdateMemberInput = CreateMemberInput;

export type MemberImageUploadInput = {
  fileName: string;
  mimeType: string;
  size: number;
  base64Data: string;
};

export type MemberFilters = {
  groupId?: string;
  status?: "active" | "graduated" | "all";
  generation?: string;
};
