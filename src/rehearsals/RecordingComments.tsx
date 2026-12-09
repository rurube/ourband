import { useId, useRef, useState, type FormEvent } from 'react'
import { useInfiniteQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { formatSongTime } from '../songs/model'
import { addRecordingComment, fetchRecordingComments, recordingKeys, type RecordingComment } from './recordings-api'

export function RecordingComments({ band, recording }: { band: string; recording: string }) {
  const queryClient = useQueryClient()
  const fieldId = useId()
  const submissionId = useRef<string | null>(null)
  const [content, setContent] = useState('')
  const queryKey = recordingKeys.comments(band, recording)
  const comments = useInfiniteQuery({
    queryKey,
    queryFn: ({ pageParam, signal }) => fetchRecordingComments(band, recording, pageParam, signal),
    initialPageParam: null as RecordingComment | null,
    getNextPageParam: page => page.next,
  })
  const save = useMutation({
    mutationFn: (id: string) => addRecordingComment(band, recording, id, content),
    onSuccess: () => {
      submissionId.current = null
      setContent('')
      void queryClient.invalidateQueries({ queryKey })
    },
  })

  function submit(event: FormEvent) {
    event.preventDefault()
    if (save.isPending) return
    submissionId.current ??= crypto.randomUUID()
    save.mutate(submissionId.current)
  }

  const items = comments.data?.pages.flatMap(page => page.items) ?? []
  return <div className="recording-comments">
    <form onSubmit={submit}>
      <label htmlFor={fieldId}>익명 댓글</label>
      <textarea id={fieldId} rows={2} required value={content} disabled={save.isPending}
        placeholder="이 녹음에 대한 소감을 남겨보세요."
        onChange={event => {
          submissionId.current = null
          save.reset()
          setContent(event.target.value)
        }} />
      <div className="comment-form-footer">
        <span>{Array.from(content.trim()).length} / 300자</span>
        <button className="secondary-button" type="submit" disabled={save.isPending || !content.trim()}>
          {save.isPending ? '등록 중…' : '댓글 등록'}
        </button>
      </div>
      {save.error && <p className="form-message error-message" role="alert">{save.error.message}</p>}
      {save.isSuccess && <p className="sr-only" role="status">댓글을 등록했습니다.</p>}
    </form>
    {comments.error && <p className="form-message error-message" role="alert">
      {comments.error.message}
      <button className="text-button" type="button" onClick={() => {
        if (comments.isFetchNextPageError) void comments.fetchNextPage()
        else void comments.refetch()
      }}>다시 시도</button>
    </p>}
    {comments.isPending && <p role="status">댓글을 불러오고 있어요…</p>}
    {items.length > 0 && <ul className="anonymous-comments">{items.map(comment => <li key={comment.id}>
      <span>익명</span>
      <time dateTime={comment.created_at}>{formatSongTime(comment.created_at)}</time>
      <p>{comment.content}</p>
    </li>)}</ul>}
    {comments.isSuccess && items.length === 0 && <p>아직 댓글이 없어요.</p>}
    {comments.hasNextPage && !comments.error && <button type="button" className="text-button" disabled={comments.isFetching} onClick={() => { void comments.fetchNextPage() }}>
      {comments.isFetchingNextPage ? '불러오는 중…' : '댓글 더 보기'}
    </button>}
  </div>
}
