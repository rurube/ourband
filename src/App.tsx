import { Navigate, Route, Routes } from 'react-router-dom'
import { RequireAuth } from './auth/RequireAuth'
import { BandPage } from './pages/BandPage'
import { Layout } from './components/Layout'
import { LoginPage } from './pages/LoginPage'
import { SongsPage } from './pages/SongsPage'
import { HomePage } from './pages/HomePage'
import { RehearsalsPage } from './pages/RehearsalsPage'
import { RecordingTimelinePage } from './pages/RecordingTimelinePage'
import { AnnouncementsPage } from './pages/AnnouncementsPage'

export function App() {
  return <Routes>
    <Route element={<Layout />}>
      <Route index element={<Navigate to="/home" replace />} />
      <Route path="login" element={<LoginPage />} />
      <Route element={<RequireAuth requireBand={false} />}><Route path="home" element={<HomePage />} /><Route path="band" element={<BandPage />} /></Route>
      <Route element={<RequireAuth />}>
      <Route path="announcements" element={<AnnouncementsPage />} />
      <Route path="songs" element={<SongsPage />} />
      <Route path="rehearsals" element={<RehearsalsPage />} />
      <Route path="rehearsals/recordings" element={<RecordingTimelinePage />} /></Route>
      <Route path="*" element={<Navigate to="/home" replace />} />
    </Route>
  </Routes>
}
