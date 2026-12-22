import { Router } from 'express';
import auth from '../../middleware/auth.js';
import optionalAuth from '../../middleware/optionalAuth.js';
import rateLimit from 'express-rate-limit';
import { acceptFriendRequest, declineFriendRequest, getFriendRequests, getUserFriends, getUserInformation, removeFriend, searchUsers, sendBugReport, sendFriendRequest, updatePassword, updateProfilePicture, updateRestaurant, updateStatus, updateUsername } from './user.controller.js';
import { deleteDevice, putDevice } from './device.controller.js';
import { convertAndCompress, uploadAvatar, uploadBugReport } from '../../utils/multer.js';
const router = Router();

// Les signalements de bug sont ouverts aux invités (sans compte) : limite
// dédiée pour éviter le spam anonyme.
const bugReportLimiter = rateLimit({
    windowMs: 15 * 60 * 1000,
    limit: 10,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
});

router.get('/me', auth, getUserInformation);

// update only username, we need username
router.put('/update-username', auth, updateUsername);

// update only password, we need password
router.put('/update-password', auth, updatePassword);

// update only restaurant, we need restaurantId
router.put('/update-restaurant', auth, updateRestaurant);

// update only status, we need status
router.put('/update-status', auth, updateStatus);

router.put('/update-profile-picture', auth, uploadAvatar.single('avatar'), convertAndCompress, updateProfilePicture);

router.get('/friends', auth, getUserFriends);

// search for users
router.get('/search', auth, searchUsers);

router.delete('/remove-friend', auth, removeFriend);

router.get('/friend-requests', auth, getFriendRequests);

router.post('/send-friend-request', auth, sendFriendRequest);
router.post('/accept-friend-request', auth, acceptFriendRequest);
router.post('/decline-friend-request', auth, declineFriendRequest);
// appareils à prévenir par notification push
router.put('/devices', auth, putDevice);
router.delete('/devices', auth, deleteDevice);

router.post('/send-bug-report', bugReportLimiter, optionalAuth, uploadBugReport.single('screenshot'), convertAndCompress, sendBugReport);

export default router;
