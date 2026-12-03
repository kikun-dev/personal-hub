-- ============================================================
-- 070: リリースの曲順と楽曲フォーメーションの枠順を文末で検証する (#495)
-- ============================================================
-- 既存の一意インデックスを利用し、同じ UPDATE 内で順番を入れ替えられるようにする。
-- 制約名は従来と同じため、重複を示すエラーの扱いも維持する。

ALTER TABLE public.orbit_release_tracks
  ADD CONSTRAINT idx_orbit_release_tracks_unique_release_track_number
  UNIQUE USING INDEX idx_orbit_release_tracks_unique_release_track_number DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE public.orbit_track_formation_members
  ADD CONSTRAINT idx_orbit_track_formation_members_unique_slot
  UNIQUE USING INDEX idx_orbit_track_formation_members_unique_slot DEFERRABLE INITIALLY IMMEDIATE;

-- 既存動画の種類を入れ替える場合も、参照されている動画 ID を維持する。
ALTER TABLE public.orbit_track_videos
  ADD CONSTRAINT idx_orbit_track_videos_unique_type
  UNIQUE USING INDEX idx_orbit_track_videos_unique_type DEFERRABLE INITIALLY IMMEDIATE;
