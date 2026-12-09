import { supabase } from '../lib/supabase'

export interface AnnouncementPreview { id: string; title: string; is_pinned: boolean; created_at: string }
export interface AnnouncementDraft { title: string; content: string; is_pinned: boolean }
export interface Announcement extends AnnouncementPreview, AnnouncementDraft { updated_at: string }

export const announcementPageSize = 10
export const announcementKeys = {
  band: (band: string) => ['announcements', band] as const,
  page: (band: string, page: number) => ['announcements', band, 'page', page] as const,
  preview: (band: string) => ['announcements', band, 'preview'] as const,
}

function client() {
  if (!supabase) throw new Error('서버 연결 설정이 필요합니다.')
  return supabase
}

function read(band: string, columns: string, signal: AbortSignal, count?: 'exact') {
  return client().from('band_announcements').select(columns, { count }).eq('band_id', band)
    .order('is_pinned', { ascending: false }).order('created_at', { ascending: false }).order('id', { ascending: false })
    .setHeader('x-band-id', band).abortSignal(AbortSignal.any([signal, AbortSignal.timeout(20_000)]))
}

export async function fetchAnnouncementPreview(band: string, signal: AbortSignal): Promise<AnnouncementPreview | null> {
  const { data, error } = await read(band, 'id,title,is_pinned,created_at', signal).limit(1).maybeSingle()
  if (error) throw new Error('공지를 불러오지 못했습니다.')
  return data as AnnouncementPreview | null
}

export async function fetchAnnouncements(band: string, page: number, signal: AbortSignal) {
  const first = page * announcementPageSize
  const { data, count, error } = await read(band, 'id,title,content,is_pinned,created_at,updated_at', signal, 'exact')
    .range(first, first + announcementPageSize - 1)
  if (error) throw new Error('공지 목록을 불러오지 못했습니다.')
  return { items: data as unknown as Announcement[], total: count ?? 0 }
}

function fail(error: { code?: string }): never {
  if (error.code === '42501') throw new Error('현재 밴드의 리더만 공지를 변경할 수 있습니다.')
  if (error.code === '23514') throw new Error('공지 제목과 본문의 길이를 확인해주세요.')
  throw new Error('요청 결과를 확인하지 못했습니다. 목록을 새로고침해 반영 여부를 확인해주세요.')
}

export async function saveAnnouncement(band: string, id: string, draft: AnnouncementDraft, original: Announcement | null) {
  const title = draft.title.trim()
  const content = draft.content.trim()
  if (!title || Array.from(title).length > 100) throw new Error('공지 제목을 1~100자로 입력해주세요.')
  if (!content || Array.from(content).length > 4000) throw new Error('공지 본문을 1~4,000자로 입력해주세요.')
  const values = { title, content, is_pinned: draft.is_pinned }
  const table = client().from('band_announcements')
  if (!original) {
    const { error } = await table.upsert({ id, band_id: band, ...values }, { onConflict: 'id', ignoreDuplicates: true })
      .setHeader('x-band-id', band).abortSignal(AbortSignal.timeout(20_000))
    if (error) fail(error)
    return
  }

  const { data, error } = await table.update(values).eq('band_id', band).eq('id', original.id).eq('updated_at', original.updated_at)
    .select('id').setHeader('x-band-id', band).abortSignal(AbortSignal.timeout(20_000)).maybeSingle()
  if (error) fail(error)
  if (!data) throw new Error('다른 곳에서 공지가 변경됐거나 권한이 바뀌었습니다. 작성 내용을 복사한 뒤 최신 공지를 확인해주세요.')
}

export async function deleteAnnouncement(band: string, original: Announcement) {
  const { data, error } = await client().from('band_announcements').delete()
    .eq('band_id', band).eq('id', original.id).eq('updated_at', original.updated_at)
    .select('id').setHeader('x-band-id', band).abortSignal(AbortSignal.timeout(20_000)).maybeSingle()
  if (error) fail(error)
  if (!data) throw new Error('공지가 이미 변경됐거나 권한이 바뀌었습니다. 최신 공지를 확인해주세요.')
}
