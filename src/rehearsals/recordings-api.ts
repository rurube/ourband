import { supabase } from '../lib/supabase'
import { normalizeYouTubeUrl } from '../songs/model'

interface Cursor { id: string; created_at: string }
export interface Recording extends Cursor { rehearsal_date: string; title: string; youtube_url: string }
export interface RecordingComment extends Cursor { content: string }
export interface RecordingDraft { date: string; title: string; url: string }

const pageSize = 20
export const recordingKeys = {
  timeline: (band: string) => ['rehearsal-recordings', band, 'timeline'] as const,
  comments: (band: string, recording: string) => ['rehearsal-recordings', band, 'comments', recording] as const,
}

function client() {
  if (!supabase) throw new Error('서버 연결 설정이 필요합니다.')
  return supabase
}

function timeout(signal?: AbortSignal) {
  const limit = AbortSignal.timeout(20_000)
  return signal ? AbortSignal.any([signal, limit]) : limit
}

function fail(error: { code?: string }, writing = false): never {
  if (error.code === '42501' || error.code === '23503') throw new Error('현재 밴드 소속과 녹음 접근 권한을 확인해주세요.')
  if (error.code === '23514' || error.code === '22007' || error.code === '22008') throw new Error('입력 내용을 확인해주세요.')
  throw new Error(writing
    ? '저장 결과를 확인하지 못했습니다. 목록을 새로고침한 뒤 다시 시도해주세요.'
    : '목록을 불러오지 못했습니다. 다시 시도해주세요.')
}

function pageFrom<T>(rows: T[]) {
  const items = rows.slice(0, pageSize)
  return { items, next: rows.length > pageSize ? items.at(-1) : undefined }
}

export async function fetchRecordings(band: string, oldestFirst: boolean, cursor: Recording | null, signal: AbortSignal) {
  let request = client().from('rehearsal_recordings').select('id,rehearsal_date,title,youtube_url,created_at')
    .eq('band_id', band)
    .order('rehearsal_date', { ascending: oldestFirst })
    .order('created_at', { ascending: oldestFirst })
    .order('id', { ascending: oldestFirst })
    .limit(pageSize + 1)
  if (cursor) {
    const cmp = oldestFirst ? 'gt' : 'lt'
    const sameDay = `rehearsal_date.eq.${cursor.rehearsal_date}`
    const sameTime = `created_at.eq."${cursor.created_at}"`
    request = request.or([
      `rehearsal_date.${cmp}.${cursor.rehearsal_date}`,
      `and(${sameDay},created_at.${cmp}."${cursor.created_at}")`,
      `and(${sameDay},${sameTime},id.${cmp}.${cursor.id})`,
    ].join(','))
  }
  const { data, error } = await request.setHeader('x-band-id', band).abortSignal(timeout(signal))
  if (error) fail(error)
  return pageFrom(data as Recording[])
}

export async function addRecording(band: string, id: string, draft: RecordingDraft) {
  const url = normalizeYouTubeUrl(draft.url)
  if (!url) throw new Error('YouTube 영상 링크를 입력해주세요.')
  const title = draft.title.trim()
  if (Array.from(title).length > 120) throw new Error('제목은 최대 120자입니다.')
  const { error } = await client().from('rehearsal_recordings')
    .upsert({ id, band_id: band, rehearsal_date: draft.date, title, youtube_url: url }, { onConflict: 'id', ignoreDuplicates: true })
    .setHeader('x-band-id', band).abortSignal(timeout())
  if (error) fail(error, true)
}

export async function fetchRecordingComments(band: string, recording: string, cursor: RecordingComment | null, signal: AbortSignal) {
  let request = client().from('rehearsal_recording_comments').select('id,content,created_at')
    .eq('band_id', band).eq('recording_id', recording)
    .order('created_at', { ascending: false }).order('id', { ascending: false })
    .limit(pageSize + 1)
  if (cursor) {
    request = request.or(`created_at.lt."${cursor.created_at}",and(created_at.eq."${cursor.created_at}",id.lt.${cursor.id})`)
  }
  const { data, error } = await request.setHeader('x-band-id', band).abortSignal(timeout(signal))
  if (error) fail(error)
  return pageFrom(data as RecordingComment[])
}

export async function addRecordingComment(band: string, recording: string, id: string, value: string) {
  const content = value.trim()
  if (!content || Array.from(content).length > 300) throw new Error('댓글을 1~300자로 입력해주세요.')
  const { error } = await client().from('rehearsal_recording_comments')
    .upsert({ id, band_id: band, recording_id: recording, content }, { onConflict: 'id', ignoreDuplicates: true })
    .setHeader('x-band-id', band).abortSignal(timeout())
  if (error) fail(error, true)
}
