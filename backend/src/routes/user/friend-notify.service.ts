import { Types } from 'mongoose';
import { pushFriendAccepted, pushFriendRequest } from '../../utils/push.js';
import { socketHandler } from '../../utils/socket.js';

type Person = { _id: Types.ObjectId; username: string };

// Appli ouverte : bandeau via la socket. Appli fermée : push (non attendu,
// Firebase ne doit pas ralentir la requête).

/** [sender] a demandé [receiver] en ami : prévient [receiver]. */
const notifyFriendRequest = (sender: Person, receiver: Person): void => {
    const recipientId = receiver._id.toString();
    socketHandler.emitToUser('notify_friend', recipientId, { type: 'request', username: sender.username });
    void pushFriendRequest({ recipientId, senderId: sender._id.toString(), senderName: sender.username });
};

/** [friend] a accepté la demande de [requester] : prévient [requester]. */
const notifyFriendAccepted = (requester: Person, friend: Person): void => {
    const recipientId = requester._id.toString();
    socketHandler.emitToUser('notify_friend', recipientId, { type: 'accepted', username: friend.username });
    void pushFriendAccepted({ recipientId, friendId: friend._id.toString(), friendName: friend.username });
};

export { notifyFriendRequest, notifyFriendAccepted };
