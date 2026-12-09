import { useEffect, useRef, useState, type FormEvent } from 'react'
import { useMutation } from '@tanstack/react-query'
import { X } from 'lucide-react'
import { deleteAnnouncement, saveAnnouncement, type Announcement, type AnnouncementDraft } from './api'

export type AnnouncementAction =
  | { mode: 'write'; original: Announcement | null }
  | { mode: 'delete'; original: Announcement }

export function AnnouncementDialog({ band, action, onClose, onSaved }: {
  band: string
  action: AnnouncementAction
  onClose: () => void
  onSaved: () => void
}) {
  const dialog = useRef<HTMLDialogElement>(null)
  const submissionId = useRef<string | null>(null)
  const { original } = action
  const [draft, setDraft] = useState<AnnouncementDraft>(() => ({
    title: original?.title ?? '', content: original?.content ?? '', is_pinned: original?.is_pinned ?? false,
  }))
  const save = useMutation({
    mutationFn: (id: string) => action.mode === 'delete'
      ? deleteAnnouncement(band, action.original)
      : saveAnnouncement(band, id, draft, original),
    onSuccess: onSaved,
  })

  useEffect(() => {
    const element = dialog.current
    element?.showModal()
    return () => element?.close()
  }, [])

  function change(values: Partial<AnnouncementDraft>) {
    submissionId.current = null
    save.reset()
    setDraft(previous => ({ ...previous, ...values }))
  }

  function submit(event: FormEvent) {
    event.preventDefault()
    if (save.isPending) return
    submissionId.current ??= original?.id ?? crypto.randomUUID()
    save.mutate(submissionId.current)
  }

  const deleting = action.mode === 'delete'
  const title = deleting ? '공지 삭제' : original ? '공지 수정' : '공지 작성'
  return <dialog ref={dialog} className="song-dialog" aria-labelledby="announcement-dialog-title" onCancel={event => {
    event.preventDefault()
    if (!save.isPending) onClose()
  }}>
    <div className="song-dialog-heading">
      <h2 id="announcement-dialog-title">{title}</h2>
      <button type="button" className="icon-button" aria-label="공지 창 닫기" disabled={save.isPending} onClick={onClose}><X size={21} /></button>
    </div>
    <form onSubmit={submit}>
      <fieldset disabled={save.isPending}>
        {deleting ? <p className="announcement-delete-copy">‘{action.original.title}’ 공지를 삭제할까요?</p> : <>
          <label htmlFor="announcement-title">제목</label>
          <input id="announcement-title" value={draft.title} required onChange={event => change({ title: event.target.value })} />
          <label htmlFor="announcement-content">본문</label>
          <textarea id="announcement-content" value={draft.content} required rows={6} onChange={event => change({ content: event.target.value })} />
          <small className="note-counter">{Array.from(draft.content.trim()).length} / 4,000자</small>
          <label className="song-confirm-control"><input type="checkbox" checked={draft.is_pinned} onChange={event => change({ is_pinned: event.target.checked })} />중요 공지로 상단에 고정</label>
        </>}
        {save.error && <p className="form-message error-message" role="alert">{save.error.message}</p>}
        <div className="song-form-actions">
          <button type="button" className="secondary-button" autoFocus={deleting} onClick={onClose}>취소</button>
          <button type="submit" className={deleting ? 'announcement-delete-button' : 'primary-button'}>
            {deleting ? (save.isPending ? '삭제 중…' : '공지 삭제') : (save.isPending ? '저장 중…' : '공지 저장')}
          </button>
        </div>
      </fieldset>
    </form>
  </dialog>
}
