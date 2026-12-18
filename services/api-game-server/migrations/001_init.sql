CREATE TABLE users(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), phone_e164 text UNIQUE NOT NULL,
 phone_hash text UNIQUE NOT NULL, display_name text, avatar_id text,
 preferred_lang varchar(2) NOT NULL DEFAULT 'ar' CHECK(preferred_lang IN ('ar','en')),
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE subscriptions(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES users,
 platform varchar(10) NOT NULL CHECK(platform IN ('ios','android')),
 product_id text NOT NULL,status varchar(20) NOT NULL,expires_at timestamptz NOT NULL,
 original_tx_id text UNIQUE NOT NULL
);
CREATE TABLE friendships(
 user_id uuid REFERENCES users,friend_id uuid REFERENCES users,status varchar(16) NOT NULL,
 PRIMARY KEY(user_id,friend_id),CHECK(user_id<>friend_id)
);
CREATE TABLE rooms(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),code varchar(8) UNIQUE NOT NULL,
 host_user_id uuid NOT NULL REFERENCES users, game_id varchar(32) NOT NULL,
 mode varchar(16) NOT NULL CHECK(mode IN ('private','random','bot','offline')),
 status varchar(16) NOT NULL DEFAULT 'open', config_json jsonb NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE seats(room_id uuid REFERENCES rooms,user_id uuid REFERENCES users,
 seat int NOT NULL, PRIMARY KEY(room_id,user_id), UNIQUE(room_id,seat));
CREATE TABLE match_history(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 room_id uuid REFERENCES rooms,game_id varchar(32) NOT NULL,mode varchar(16) NOT NULL,
 results_json jsonb NOT NULL,ended_at timestamptz NOT NULL DEFAULT now());
