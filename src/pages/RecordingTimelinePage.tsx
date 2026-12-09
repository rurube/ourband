import { useState } from 'react'
import { useInfiniteQuery, useQueryClient } from '@tanstack/react-query'
import { ArrowLeft, CalendarDays, ExternalLink, Headphones, MessageCircle, Plus, RefreshCw, Youtube } from 'lucide-react'
import { Link } from 'react-router-dom'
import { useAuth } from '../auth/AuthProvider'
import { EmptyState } from '../components/EmptyState'
import { formatRehearsalDate } from '../rehearsals/model'
import { RecordingComments } from '../rehearsals/RecordingComments'
import { RecordingEditor } from '../rehearsals/RecordingEditor'
import { fetchRecordings, recordingKeys, type Recording } from '../rehearsals/recordings-api'

function RecordingCard({ band, recording }: { band: string; recording: Recording }) {
  const [commentsOpened, setCommentsOpened] = useState(false)
  return <article className="panel recording-card">
    <div className="recording-card-heading">
      <span className="recording-video-icon"><Youtube size={22} aria-hidden="true" /></span>
      <h3>{recording.title || '합주 녹음'}</h3>
      <a className="secondary-button" href={recording.youtube_url} target="_blank" rel="noopener noreferrer">
        YouTube에서 듣기 <ExternalLink size={14} aria-hidden="true" />
      </a>
    </div>
    <details onToggle={event => { if (event.currentTarget.open) setCommentsOpened(true) }}>
      <summary><MessageCircle size={15} aria-hidden="true" />댓글 보기·작성</summary>
      {commentsOpened && <RecordingComments band={band} recording={recording.id} />}
    </details>
  </article>
}

export function RecordingTimelinePage() {
  const { profile } = useAuth()
  const band = profile!.band_id
  const queryClient = useQueryClient()
  const [oldestFirst, setOldestFirst] = useState(false)
  const [editing, setEditing] = useState(false)
  const [notice, setNotice] = useState('')
  const timelineKey = recordingKeys.timeline(band)
  const timeline = useInfiniteQuery({
    queryKey: [...timelineKey, oldestFirst],
    queryFn: ({ pageParam, signal }) => fetchRecordings(band, oldestFirst, pageParam, signal),
    initialPageParam: null as Recording | null,
    getNextPageParam: page => page.next,
  })

  const dates = new Map<string, Recording[]>()
  for (const page of timeline.data?.pages ?? []) {
    for (const recording of page.items) {
      const group = dates.get(recording.rehearsal_date)
      if (group) group.push(recording)
      else dates.set(recording.rehearsal_date, [recording])
    }
  }

  return <div className="dashboard-page recording-page">
    <Link to="/rehearsals" className="recording-back"><ArrowLeft size={16} aria-hidden="true" />합주 관리</Link>
    <div className="page-heading recording-page-heading">
      <div>
        <h1>합주 녹음 타임라인 <Headphones size={28} aria-hidden="true" /></h1>
        <p>{profile?.bandName}의 합주 녹음을 날짜별로 모아 들어요.</p>
      </div>
      <button type="button" className="primary-button" onClick={() => { setNotice(''); setEditing(true) }}>
        <Plus size={18} aria-hidden="true" />녹음 추가
      </button>
    </div>
    <div className="recording-toolbar">
      <label>정렬
        <select value={oldestFirst ? 'oldest' : 'newest'} onChange={event => setOldestFirst(event.target.value === 'oldest')}>
          <option value="newest">최신 합주부터</option>
          <option value="oldest">오래된 합주부터</option>
        </select>
      </label>
      <button type="button" className="icon-button" aria-label="녹음 타임라인 새로고침" disabled={timeline.isFetching} onClick={() => { void timeline.refetch() }}>
        <RefreshCw size={16} aria-hidden="true" />
      </button>
    </div>
    {notice && <p className="form-message song-success" role="status">{notice}</p>}
    {timeline.error && <p className="form-message error-message" role="alert">
      {timeline.error.message}
      <button type="button" className="text-button" onClick={() => {
        if (timeline.isFetchNextPageError) void timeline.fetchNextPage()
        else void timeline.refetch()
      }}>다시 시도</button>
    </p>}
    {timeline.isPending && <p className="home-empty" role="status">합주 녹음을 불러오고 있어요…</p>}
    {timeline.isSuccess && dates.size === 0 && <div className="panel">
      <EmptyState icon={Headphones} title="아직 합주 녹음이 없어요" description="녹음 추가에서 합주 날짜와 YouTube 영상 링크를 남겨보세요." />
    </div>}
    <div className="recording-timeline">
      {Array.from(dates, ([date, recordings]) => <section className="recording-day" key={date} aria-labelledby={`recording-day-${date}`}>
        <h2 id={`recording-day-${date}`}><CalendarDays size={17} aria-hidden="true" /><time dateTime={date}>{formatRehearsalDate(date)}</time></h2>
        {recordings.map(recording => <RecordingCard key={recording.id} band={band} recording={recording} />)}
      </section>)}
    </div>
    {timeline.hasNextPage && !timeline.error && <div className="recording-more">
      <button type="button" className="secondary-button" disabled={timeline.isFetching} onClick={() => { void timeline.fetchNextPage() }}>
        {timeline.isFetchingNextPage ? '불러오는 중…' : '녹음 더 보기'}
      </button>
    </div>}
    {editing && <RecordingEditor band={band} onClose={() => setEditing(false)} onSaved={() => {
      setEditing(false)
      setNotice('합주 녹음을 추가했습니다.')
      void queryClient.invalidateQueries({ queryKey: timelineKey })
    }} />}
  </div>
}
