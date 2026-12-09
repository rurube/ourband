import { useEffect, useState } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { Megaphone, Pencil, Pin, Plus, RefreshCw, Trash2 } from 'lucide-react'
import { AnnouncementDialog, type AnnouncementAction } from '../announcements/AnnouncementDialog'
import { announcementKeys, announcementPageSize, fetchAnnouncements } from '../announcements/api'
import { useAuth } from '../auth/AuthProvider'
import { EmptyState } from '../components/EmptyState'
import { formatSongTime } from '../songs/model'

export function AnnouncementsPage() {
  const { profile } = useAuth()
  const band = profile!.band_id
  const canManage = profile?.band_role === 'leader'
  const client = useQueryClient()
  const [page, setPage] = useState(0)
  const [action, setAction] = useState<AnnouncementAction | null>(null)
  const [status, setStatus] = useState('')
  const announcements = useQuery({
    queryKey: announcementKeys.page(band, page),
    queryFn: ({ signal }) => fetchAnnouncements(band, page, signal),
  })
  const totalPages = Math.max(1, Math.ceil((announcements.data?.total ?? 0) / announcementPageSize))

  useEffect(() => {
    if (announcements.data && !announcements.isFetching && page >= totalPages) setPage(totalPages - 1)
  }, [announcements.data, announcements.isFetching, page, totalPages])

  function open(next: AnnouncementAction) {
    setStatus('')
    setAction(next)
  }

  function saved() {
    if (!action) return
    setStatus(action.mode === 'delete' ? '공지를 삭제했습니다.' : action.original ? '공지를 수정했습니다.' : '공지를 등록했습니다.')
    if (action.mode === 'write') setPage(0)
    setAction(null)
    const queryKey = announcementKeys.band(band)
    // A request started before the write may still be loading its first page.
    void client.cancelQueries({ queryKey }).then(() => client.invalidateQueries({ queryKey }))
  }

  return <div className="dashboard-page announcements-page">
    <div className="page-heading announcements-heading">
      <div><h1>밴드 공지 <Megaphone size={26} aria-hidden="true" /></h1><p>{profile?.bandName}</p></div>
      <div className="announcement-actions">
        <button type="button" className="icon-button" aria-label="공지 새로고침" disabled={announcements.isFetching} onClick={() => { void announcements.refetch() }}><RefreshCw size={17} aria-hidden="true" /></button>
        {canManage && <button type="button" className="primary-button" onClick={() => open({ mode: 'write', original: null })}><Plus size={17} aria-hidden="true" />공지 작성</button>}
      </div>
    </div>
    {status && <p className="form-message song-success" role="status">{status}</p>}
    {announcements.error && <p className="form-message error-message" role="alert">{announcements.error.message}<button type="button" className="text-button" onClick={() => { void announcements.refetch() }}>다시 시도</button></p>}
    {announcements.isPending && <p className="home-empty" role="status">공지를 불러오고 있어요…</p>}
    {announcements.isSuccess && announcements.data.total === 0 && <div className="panel">
      <EmptyState icon={Megaphone} title="아직 공지가 없어요" description={canManage ? '밴드 멤버에게 공유할 소식을 올려보세요.' : '새 공지가 올라오면 여기에서 확인할 수 있어요.'} />
    </div>}
    {announcements.data?.items.map(item => <article className={item.is_pinned ? 'panel announcement-card pinned' : 'panel announcement-card'} key={item.id}>
      <details>
        <summary>
          <span className="announcement-title">{item.title}</span>
          {item.is_pinned && <span className="announcement-pin"><Pin size={13} aria-hidden="true" />고정</span>}
        </summary>
        <p className="announcement-content">{item.content}</p>
      </details>
      <div className="announcement-meta">
        <time dateTime={item.created_at}>{formatSongTime(item.created_at)}</time>
        {canManage && <div className="announcement-actions">
          <button type="button" className="text-button" aria-label={`${item.title} 수정`} onClick={() => open({ mode: 'write', original: item })}><Pencil size={14} aria-hidden="true" />수정</button>
          <button type="button" className="text-button" aria-label={`${item.title} 삭제`} onClick={() => open({ mode: 'delete', original: item })}><Trash2 size={14} aria-hidden="true" />삭제</button>
        </div>}
      </div>
    </article>)}
    {(totalPages > 1 || page > 0) && <nav className="song-pagination" aria-label="공지 페이지">
      <button type="button" disabled={page === 0 || announcements.isFetching} onClick={() => setPage(page - 1)}>이전</button>
      <span>{page + 1} / {totalPages}</span>
      <button type="button" disabled={page + 1 >= totalPages || announcements.isFetching} onClick={() => setPage(page + 1)}>다음</button>
    </nav>}
    {action && <AnnouncementDialog band={band} action={action} onClose={() => setAction(null)} onSaved={saved} />}
  </div>
}
