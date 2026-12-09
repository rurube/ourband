import { useEffect, useRef, useState, type FormEvent } from 'react'
import { useMutation } from '@tanstack/react-query'
import { Save, X } from 'lucide-react'
import { seoulToday } from '../home/api'
import { addRecording, type RecordingDraft } from './recordings-api'

export function RecordingEditor({ band, onClose, onSaved }: { band: string; onClose: () => void; onSaved: () => void }) {
  const dialog = useRef<HTMLDialogElement>(null)
  const submissionId = useRef<string | null>(null)
  const [draft, setDraft] = useState<RecordingDraft>(() => ({ date: seoulToday(), title: '', url: '' }))
  const save = useMutation({
    mutationFn: (id: string) => addRecording(band, id, draft),
    onSuccess: onSaved,
  })

  useEffect(() => {
    const node = dialog.current
    node?.showModal()
    return () => node?.close()
  }, [])

  function change(field: keyof RecordingDraft, value: string) {
    submissionId.current = null
    save.reset()
    setDraft(previous => ({ ...previous, [field]: value }))
  }

  function submit(event: FormEvent) {
    event.preventDefault()
    if (save.isPending) return
    submissionId.current ??= crypto.randomUUID()
    save.mutate(submissionId.current)
  }

  return <dialog ref={dialog} className="song-dialog" aria-labelledby="recording-editor-title" onCancel={event => {
    event.preventDefault()
    if (!save.isPending) onClose()
  }}>
    <div className="song-dialog-heading">
      <h2 id="recording-editor-title">합주 녹음 추가</h2>
      <button type="button" className="icon-button" aria-label="녹음 추가 닫기" disabled={save.isPending} onClick={onClose}><X size={21} /></button>
    </div>
    <form onSubmit={submit}>
      <fieldset disabled={save.isPending}>
        <label htmlFor="recording-date">합주 날짜</label>
        <input id="recording-date" type="date" required min="1900-01-01" max="2100-12-31" value={draft.date} onChange={event => change('date', event.target.value)} />
        <label htmlFor="recording-title">제목 <span>선택</span></label>
        <input id="recording-title" type="text" placeholder="예: 〈곡 제목〉 두 번째 테이크" value={draft.title} onChange={event => change('title', event.target.value)} />
        <label htmlFor="recording-url">YouTube 영상 링크</label>
        <input id="recording-url" type="url" required maxLength={2048} placeholder="https://youtu.be/…" value={draft.url} onChange={event => change('url', event.target.value)} />
        {save.error && <p className="form-message error-message" role="alert">{save.error.message}</p>}
        <div className="song-form-actions">
          <button type="button" className="secondary-button" onClick={onClose}>취소</button>
          <button type="submit" className="primary-button"><Save size={16} />{save.isPending ? '저장 중…' : '녹음 저장'}</button>
        </div>
      </fieldset>
    </form>
  </dialog>
}
