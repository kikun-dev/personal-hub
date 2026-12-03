import { APP_ROUTES } from "@/lib/routes";

export type AppNavigationItem = {
  href: string;
  label: string;
  allowedRoles?: readonly string[];
};

// 主要閲覧: メンバー / 楽曲 / リリース / ライブ。Header ではフラットに並べる。
export const PRIMARY_NAV_ITEMS: AppNavigationItem[] = [
  { href: APP_ROUTES.members, label: "メンバー" },
  { href: APP_ROUTES.songs, label: "楽曲" },
  { href: APP_ROUTES.releases, label: "リリース" },
  { href: APP_ROUTES.lives, label: "ライブ" },
];

// アーカイブ: 制作陣 / 会場 / 聖地マップ / Wiki。Header では「アーカイブ」dropdown に格納する。
export const ARCHIVE_NAV_ITEMS: AppNavigationItem[] = [
  { href: APP_ROUTES.people, label: "制作陣" },
  { href: APP_ROUTES.venues, label: "会場" },
  { href: APP_ROUTES.spots, label: "聖地マップ" },
  { href: APP_ROUTES.wiki, label: "Wiki" },
];

// ユーザー別データと編集・管理の導線を、ロールごとに表示する。
export const ACCOUNT_NAV_ITEMS: AppNavigationItem[] = [
  { href: APP_ROUTES.mypage, label: "マイページ", allowedRoles: ["admin", "viewer"] },
  { href: APP_ROUTES.admin, label: "編集", allowedRoles: ["editor"] },
  { href: APP_ROUTES.admin, label: "管理", allowedRoles: ["admin"] },
];

// Mobile ドロワー用のフラット項目リスト（見出しなし。主要閲覧 → アーカイブ → アカウントの順）。
// Desktop は PRIMARY / ARCHIVE / ACCOUNT を個別に参照するため、それらの配列は分けたまま維持する。
export const MOBILE_NAV_ITEMS: AppNavigationItem[] = [
  ...PRIMARY_NAV_ITEMS,
  ...ARCHIVE_NAV_ITEMS,
  ...ACCOUNT_NAV_ITEMS,
];

export function isNavigationItemActive(pathname: string, href: string): boolean {
  return pathname === href || (href !== "/" && pathname.startsWith(href));
}

// コスメティックな出し分け専用（防御は middleware / requireAdmin / RLS が担う）。
export function filterNavItemsForRole(
  items: AppNavigationItem[],
  role: string | null
): AppNavigationItem[] {
  return items.filter((item) => !item.allowedRoles || item.allowedRoles.includes(role ?? ""));
}
