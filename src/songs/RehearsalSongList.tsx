import { useEffect, useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { CheckCheck, ChevronDown, ListMusic, Music2 } from 'lucide-react'
import { EmptyState } from '../components/EmptyState'
import { fetchCatalog, fetchCompletedSongs, pageSize, songKeys, type CatalogFilters } from './api'
import type { Song } from './model'
import { SongCollection } from './SongCollection'
import { SongSkeleton } from './SongCard'

export function RehearsalSongList({ bandId, completed = false, count, onEdit, onOpen, onStatus }: {
  bandId: string
  completed?: boolean
  count?: number
  onEdit: (song: Song) => void
  onOpen: (id: string) => void
  onStatus: (message: string) => void
}) {
  const [expanded, setExpanded] = useState(false)
  const [page, setPage] = useState(0)
  const filters: CatalogFilters = { search: '', vocal: null, confirmed: true, sort: 'recent', page }
  const catalog = useQuery({
    queryKey: completed ? songKeys.completed(bandId, page) : songKeys.catalog(bandId, filters),
    enabled: expanded,
    queryFn: ({ signal }) => completed ? fetchCompletedSongs(bandId, page, signal) : fetchCatalog(bandId, filters, signal),
  })
  const pages = Math.max(1, Math.ceil((catalog.data?.total ?? 0) / pageSize))
  const total = expanded ? catalog.data?.total ?? count : count ?? catalog.data?.total
  const label = completed ? '합주 완료곡' : '합주 확정곡'
  const Icon = completed ? CheckCheck : Music2

  useEffect(() => {
    if (catalog.data && !catalog.isFetching && page >= pages) setPage(pages - 1)
  }, [catalog.data, catalog.isFetching, page, pages])

  return <details className="panel confirmed-panel" onToggle={event => setExpanded(event.currentTarget.open)}>
    <summary><span><Icon size={18} aria-hidden="true" />{label} <span className="count-badge">{total ?? '—'}</span></span><ChevronDown size={18} aria-hidden="true" /></summary>
    {expanded && <div className="confirmed-content">
      {catalog.isPending ? <SongSkeleton /> : catalog.error ? <p className="form-message error-message" role="alert">
        {catalog.error.message}<button className="text-button" onClick={() => { void catalog.refetch() }}>다시 시도</button>
      </p> : catalog.data.songs.length ? <>
        <SongCollection bandId={bandId} songs={catalog.data.songs} onEdit={onEdit} onOpen={onOpen} onStatus={onStatus} />
        {pages > 1 && <nav className="song-pagination" aria-label={`${label} 페이지`}>
          <button disabled={page === 0 || catalog.isFetching} onClick={() => setPage(page - 1)}>이전</button>
          <span>{page + 1} / {pages}</span>
          <button disabled={page >= pages - 1 || page >= 5000 || catalog.isFetching} onClick={() => setPage(page + 1)}>다음</button>
        </nav>}
      </> : <EmptyState icon={ListMusic}
        title={completed ? '아직 합주 완료곡이 없어요' : '합주를 기다리는 확정곡이 없어요'}
        description={completed ? '확정곡에서 합주 완료를 체크하면 이곳에 모입니다.' : '희망곡에서 합주 확정을 체크하면 이곳에 모입니다.'} />}
    </div>}
  </details>
}
