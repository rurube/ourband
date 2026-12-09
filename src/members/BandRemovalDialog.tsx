import { useEffect, useRef, useState, type FormEvent } from 'react'
import { useMutation } from '@tanstack/react-query'
import { X } from 'lucide-react'
import { supabase } from '../lib/supabase'

export type BandRemoval =
  | { mode: 'member'; band: string; bandName: string; user: string; nickname: string; joinedAt: string }
  | { mode: 'band'; band: string; bandName: string }

export function BandRemovalDialog({ action, onClose, onDone, onError }: {
  action: BandRemoval
  onClose: () => void
  onDone: () => void
  onError: () => void
}) {
  const dialog = useRef<HTMLDialogElement>(null)
  const [confirmation, setConfirmation] = useState('')
  const deletingBand = action.mode === 'band'
  const mutation = useMutation({
    mutationFn: async () => {
      if (!supabase) throw new Error('서버 연결 설정이 필요합니다.')
      const request = action.mode === 'band'
        ? supabase.rpc('delete_band', { p_band_id: action.band, p_confirmation: confirmation })
        : supabase.rpc('remove_band_member', { p_band_id: action.band, p_target: action.user, p_joined_at: action.joinedAt })
      const { data, error } = await request.setHeader('x-band-id', action.band).abortSignal(AbortSignal.timeout(20_000))
      if (error?.code === '42501') throw new Error('이 밴드의 현재 리더만 실행할 수 있습니다.')
      if (error?.code === '22023') throw new Error('밴드 이름이나 멤버 정보가 바뀌었습니다. 최신 정보를 확인해주세요.')
      if (error) throw new Error('처리 결과를 확인하지 못했습니다. 목록을 새로고침해 반영 여부를 확인해주세요.')
      if (action.mode === 'member' && data !== true) throw new Error('멤버의 소속이 변경되었습니다. 닫고 목록에서 다시 확인해주세요.')
    },
    onSuccess: onDone,
    onError,
  })

  useEffect(() => {
    const element = dialog.current
    element?.showModal()
    return () => element?.close()
  }, [])

  function submit(event: FormEvent) {
    event.preventDefault()
    if (mutation.isPending || (deletingBand && confirmation !== action.bandName)) return
    mutation.mutate()
  }

  return <dialog ref={dialog} className="song-dialog band-removal-dialog" aria-labelledby="band-removal-title" onCancel={event => {
    event.preventDefault()
    if (!mutation.isPending) onClose()
  }}>
    <div className="song-dialog-heading">
      <h2 id="band-removal-title">{deletingBand ? '밴드 영구 삭제' : '멤버 내보내기'}</h2>
      <button type="button" className="icon-button" aria-label="확인 창 닫기" disabled={mutation.isPending} onClick={onClose}><X size={21} aria-hidden="true" /></button>
    </div>
    <form onSubmit={submit}>
      <fieldset disabled={mutation.isPending}>
        {action.mode === 'band' ? <>
          <p><strong>{action.bandName}</strong>의 멤버 목록, 희망곡, 합주 일정, 녹음 링크와 댓글, 공지를 모두 삭제합니다. 삭제 후 복구할 수 없습니다.</p>
          <p>개인 계정과 다른 밴드의 활동은 계속 이용할 수 있습니다.</p>
          <label htmlFor="band-deletion-confirmation">확인하려면 밴드 이름을 입력하세요</label>
          <input id="band-deletion-confirmation" autoComplete="off" value={confirmation} onChange={event => setConfirmation(event.target.value)} required />
        </> : <>
          <p><strong>{action.nickname}</strong>님을 <strong>{action.bandName}</strong>에서 내보낼까요?</p>
          <p>이 밴드의 접근 권한을 해제하고 기존 합주 배정에는 닉네임을 남깁니다. 유효한 초대 코드로 다시 참여할 수 있습니다.</p>
        </>}
        {mutation.error && <p className="form-message error-message" role="alert">{mutation.error.message}</p>}
        <div className="song-form-actions">
          <button type="button" className="secondary-button" autoFocus onClick={onClose}>취소</button>
          <button type="submit" className="band-remove-button" disabled={deletingBand && confirmation !== action.bandName}>
            {mutation.isPending ? '처리 중…' : deletingBand ? '밴드 영구 삭제' : '멤버 내보내기'}
          </button>
        </div>
      </fieldset>
    </form>
  </dialog>
}
