;; FitCoin Challenges Contract
;; Manages fitness challenges, workout tracking, and challenge completions

;; Define contract errors
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-CHALLENGE-NOT-FOUND (err u201))
(define-constant ERR-ALREADY-REGISTERED (err u202))
(define-constant ERR-NOT-REGISTERED (err u203))
(define-constant ERR-CHALLENGE-EXPIRED (err u204))
(define-constant ERR-CHALLENGE-NOT-ACTIVE (err u205))
(define-constant ERR-INVALID-WORKOUT (err u206))
(define-constant ERR-ALREADY-COMPLETED (err u207))
(define-constant ERR-INSUFFICIENT-PROGRESS (err u208))
(define-constant ERR-INVALID-PARAMETERS (err u209))
(define-constant ERR-WORKOUT-NOT-FOUND (err u210))
(define-constant ERR-VERIFICATION-FAILED (err u211))

;; Define constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-CHALLENGES u1000)
(define-constant MAX-PARTICIPANTS-PER-CHALLENGE u100)
(define-constant MIN-CHALLENGE-DURATION u1) ;; 1 day
(define-constant MAX-CHALLENGE_DURATION u365) ;; 1 year
(define-constant COMPLETION-VERIFICATION-WINDOW u144) ;; 24 hours in blocks

;; Challenge status constants
(define-constant CHALLENGE-STATUS-ACTIVE "active")
(define-constant CHALLENGE-STATUS-COMPLETED "completed")
(define-constant CHALLENGE-STATUS-EXPIRED "expired")
(define-constant CHALLENGE-STATUS-PAUSED "paused")

;; Workout verification status
(define-constant WORKOUT-STATUS-PENDING "pending")
(define-constant WORKOUT-STATUS-VERIFIED "verified")
(define-constant WORKOUT-STATUS-REJECTED "rejected")

;; Define challenge structure
(define-map challenges
  { challenge-id: uint }
  {
    creator: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    category: (string-ascii 20), ;; cardio, strength, flexibility, etc.
    target-metric: uint, ;; distance, reps, duration, etc.
    duration-days: uint,
    reward-amount: uint,
    start-block: uint,
    end-block: uint,
    participants-count: uint,
    completions-count: uint,
    status: (string-ascii 20),
    created-at: uint,
    is-public: bool
  }
)

;; Define challenge participants
(define-map challenge-participants
  { challenge-id: uint, participant: principal }
  {
    registered-at: uint,
    current-progress: uint,
    workouts-submitted: uint,
    is-completed: bool,
    completion-block: uint,
    total-reward-earned: uint
  }
)

;; Define workout submissions
(define-map workout-submissions
  { submission-id: uint }
  {
    challenge-id: uint,
    participant: principal,
    workout-type: (string-ascii 20),
    metric-achieved: uint, ;; distance, reps, minutes, etc.
    intensity-level: uint, ;; 1-10 scale
    duration-minutes: uint,
    notes: (string-ascii 200),
    submitted-at: uint,
    verification-status: (string-ascii 20),
    verified-by: (optional principal),
    verified-at: (optional uint)
  }
)

;; Define challenge leaderboards
(define-map challenge-leaderboard
  { challenge-id: uint, rank: uint }
  {
    participant: principal,
    total-progress: uint,
    completion-time: uint,
    bonus-points: uint
  }
)

;; Define user achievements
(define-map user-achievements
  { user: principal }
  {
    challenges-completed: uint,
    total-workouts: uint,
    total-distance: uint, ;; in meters
    total-duration: uint, ;; in minutes
    streak-record: uint,
    favorite-category: (string-ascii 20),
    achievement-points: uint,
    badges-earned: uint
  }
)

;; Track counters
(define-data-var challenge-counter uint u0)
(define-data-var submission-counter uint u0)
(define-data-var total-active-challenges uint u0)

;; Initialize contract
(begin
  ;; Create a sample challenge
  (map-set challenges
    { challenge-id: u1 }
    {
      creator: CONTRACT-OWNER,
      title: "Welcome 5K Challenge",
      description: "Complete a 5km run or walk to earn your first FIT tokens",
      category: "cardio",
      target-metric: u5000, ;; 5km in meters
      duration-days: u30,
      reward-amount: u100000, ;; 100 FIT tokens
      start-block: stacks-block-height,
      end-block: (+ stacks-block-height u4320), ;; ~30 days
      participants-count: u0,
      completions-count: u0,
      status: CHALLENGE-STATUS-ACTIVE,
      created-at: stacks-block-height,
      is-public: true
    }
  )
  (var-set challenge-counter u1)
  (var-set total-active-challenges u1)
)

;; Public function: Create a new fitness challenge
(define-public (create-challenge (title (string-ascii 100)) (description (string-ascii 500)) (category (string-ascii 20)) (target-metric uint) (duration-days uint) (reward-amount uint) (is-public bool))
  (let 
    (
      (challenge-id (+ (var-get challenge-counter) u1))
      (creator tx-sender)
      (end-block (+ stacks-block-height (* duration-days u144))) ;; ~144 blocks per day
    )
    (asserts! (< (var-get challenge-counter) MAX-CHALLENGES) ERR-NOT-AUTHORIZED)
    (asserts! (> target-metric u0) ERR-INVALID-PARAMETERS)
    (asserts! (and (>= duration-days MIN-CHALLENGE-DURATION) (<= duration-days MAX-CHALLENGE_DURATION)) ERR-INVALID-PARAMETERS)
    (asserts! (> reward-amount u0) ERR-INVALID-PARAMETERS)
    
    (map-set challenges
      { challenge-id: challenge-id }
      {
        creator: creator,
        title: title,
        description: description,
        category: category,
        target-metric: target-metric,
        duration-days: duration-days,
        reward-amount: reward-amount,
        start-block: stacks-block-height,
        end-block: end-block,
        participants-count: u0,
        completions-count: u0,
        status: CHALLENGE-STATUS-ACTIVE,
        created-at: stacks-block-height,
        is-public: is-public
      }
    )
    
    (var-set challenge-counter challenge-id)
    (var-set total-active-challenges (+ (var-get total-active-challenges) u1))
    (ok challenge-id)
  )
)

;; Public function: Register for a challenge
(define-public (register-for-challenge (challenge-id uint))
  (let 
    (
      (participant tx-sender)
      (challenge-data (unwrap! (map-get? challenges { challenge-id: challenge-id }) ERR-CHALLENGE-NOT-FOUND))
    )
    (asserts! (is-eq (get status challenge-data) CHALLENGE-STATUS-ACTIVE) ERR-CHALLENGE-NOT-ACTIVE)
    (asserts! (<= stacks-block-height (get end-block challenge-data)) ERR-CHALLENGE-EXPIRED)
    (asserts! (< (get participants-count challenge-data) MAX-PARTICIPANTS-PER-CHALLENGE) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? challenge-participants { challenge-id: challenge-id, participant: participant })) ERR-ALREADY-REGISTERED)
    
    ;; Register participant
    (map-set challenge-participants
      { challenge-id: challenge-id, participant: participant }
      {
        registered-at: stacks-block-height,
        current-progress: u0,
        workouts-submitted: u0,
        is-completed: false,
        completion-block: u0,
        total-reward-earned: u0
      }
    )
    
    ;; Update challenge participant count
    (map-set challenges
      { challenge-id: challenge-id }
      (merge challenge-data { participants-count: (+ (get participants-count challenge-data) u1) })
    )
    
    ;; Initialize user achievements if not exists
    (if (is-none (map-get? user-achievements { user: participant }))
      (map-set user-achievements
        { user: participant }
        {
          challenges-completed: u0,
          total-workouts: u0,
          total-distance: u0,
          total-duration: u0,
          streak-record: u0,
          favorite-category: (get category challenge-data),
          achievement-points: u0,
          badges-earned: u0
        }
      )
      true
    )
    
    (ok true)
  )
)

;; Public function: Submit workout for challenge
(define-public (submit-workout (challenge-id uint) (workout-type (string-ascii 20)) (metric-achieved uint) (intensity-level uint) (duration-minutes uint) (notes (string-ascii 200)))
  (let 
    (
      (participant tx-sender)
      (submission-id (+ (var-get submission-counter) u1))
      (challenge-data (unwrap! (map-get? challenges { challenge-id: challenge-id }) ERR-CHALLENGE-NOT-FOUND))
      (participant-data (unwrap! (map-get? challenge-participants { challenge-id: challenge-id, participant: participant }) ERR-NOT-REGISTERED))
    )
    (asserts! (is-eq (get status challenge-data) CHALLENGE-STATUS-ACTIVE) ERR-CHALLENGE-NOT-ACTIVE)
    (asserts! (<= stacks-block-height (get end-block challenge-data)) ERR-CHALLENGE-EXPIRED)
    (asserts! (not (get is-completed participant-data)) ERR-ALREADY-COMPLETED)
    (asserts! (> metric-achieved u0) ERR-INVALID-WORKOUT)
    (asserts! (and (>= intensity-level u1) (<= intensity-level u10)) ERR-INVALID-WORKOUT)
    (asserts! (> duration-minutes u0) ERR-INVALID-WORKOUT)
    
    ;; Create workout submission
    (map-set workout-submissions
      { submission-id: submission-id }
      {
        challenge-id: challenge-id,
        participant: participant,
        workout-type: workout-type,
        metric-achieved: metric-achieved,
        intensity-level: intensity-level,
        duration-minutes: duration-minutes,
        notes: notes,
        submitted-at: stacks-block-height,
        verification-status: WORKOUT-STATUS-PENDING,
        verified-by: none,
        verified-at: none
      }
    )
    
    ;; Update participant progress
    (let 
      (
        (new-progress (+ (get current-progress participant-data) metric-achieved))
        (updated-participant-data (merge participant-data {
          current-progress: new-progress,
          workouts-submitted: (+ (get workouts-submitted participant-data) u1)
        }))
      )
      (map-set challenge-participants
        { challenge-id: challenge-id, participant: participant }
        updated-participant-data
      )
      
      ;; Check if challenge is completed
      (if (>= new-progress (get target-metric challenge-data))
        (try! (complete-challenge challenge-id participant))
        true
      )
    )
    
    ;; Update user achievements
    (update-user-achievements participant workout-type metric-achieved duration-minutes)
    
    (var-set submission-counter submission-id)
    (ok submission-id)
  )
)

;; Public function: Verify workout submission (admin only)
(define-public (verify-workout (submission-id uint) (approved bool))
  (let 
    (
      (submission-data (unwrap! (map-get? workout-submissions { submission-id: submission-id }) ERR-WORKOUT-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get verification-status submission-data) WORKOUT-STATUS-PENDING) ERR-VERIFICATION-FAILED)
    
    (map-set workout-submissions
      { submission-id: submission-id }
      (merge submission-data {
        verification-status: (if approved WORKOUT-STATUS-VERIFIED WORKOUT-STATUS-REJECTED),
        verified-by: (some tx-sender),
        verified-at: (some stacks-block-height)
      })
    )
    
    (ok true)
  )
)

;; Public function: Complete challenge (internal)
(define-public (complete-challenge (challenge-id uint) (participant principal))
  (let 
    (
      (challenge-data (unwrap! (map-get? challenges { challenge-id: challenge-id }) ERR-CHALLENGE-NOT-FOUND))
      (participant-data (unwrap! (map-get? challenge-participants { challenge-id: challenge-id, participant: participant }) ERR-NOT-REGISTERED))
      (reward-amount (get reward-amount challenge-data))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (not (get is-completed participant-data)) ERR-ALREADY-COMPLETED)
    (asserts! (>= (get current-progress participant-data) (get target-metric challenge-data)) ERR-INSUFFICIENT-PROGRESS)
    
    ;; Mark participant as completed
    (map-set challenge-participants
      { challenge-id: challenge-id, participant: participant }
      (merge participant-data {
        is-completed: true,
        completion-block: stacks-block-height,
        total-reward-earned: reward-amount
      })
    )
    
    ;; Update challenge completion count
    (map-set challenges
      { challenge-id: challenge-id }
      (merge challenge-data { completions-count: (+ (get completions-count challenge-data) u1) })
    )
    
    ;; Update user achievements
    (let 
      (
        (user-data (get-user-achievements participant))
      )
      (map-set user-achievements
        { user: participant }
        (merge user-data {
          challenges-completed: (+ (get challenges-completed user-data) u1),
          achievement-points: (+ (get achievement-points user-data) u100)
        })
      )
    )
    
    (ok true)
  )
)

;; Private function: Update user achievements
(define-private (update-user-achievements (user principal) (workout-type (string-ascii 20)) (metric uint) (duration uint))
  (let 
    (
      (user-data (get-user-achievements user))
    )
    (map-set user-achievements
      { user: user }
      (merge user-data {
        total-workouts: (+ (get total-workouts user-data) u1),
        total-distance: (if (or (is-eq workout-type "cardio") (is-eq workout-type "running")) 
                           (+ (get total-distance user-data) metric)
                           (get total-distance user-data)),
        total-duration: (+ (get total-duration user-data) duration),
        achievement-points: (+ (get achievement-points user-data) u10)
      })
    )
    true
  )
)

;; Read-only function: Get challenge details
(define-read-only (get-challenge-details (challenge-id uint))
  (map-get? challenges { challenge-id: challenge-id })
)

;; Read-only function: Get challenge participant info
(define-read-only (get-participant-info (challenge-id uint) (participant principal))
  (map-get? challenge-participants { challenge-id: challenge-id, participant: participant })
)

;; Read-only function: Get workout submission
(define-read-only (get-workout-submission (submission-id uint))
  (map-get? workout-submissions { submission-id: submission-id })
)

;; Read-only function: Get user achievements
(define-read-only (get-user-achievements (user principal))
  (default-to 
    { challenges-completed: u0, total-workouts: u0, total-distance: u0, total-duration: u0, streak-record: u0, favorite-category: "cardio", achievement-points: u0, badges-earned: u0 }
    (map-get? user-achievements { user: user })
  )
)

;; Read-only function: Check if user is registered for challenge
(define-read-only (is-registered-for-challenge (challenge-id uint) (user principal))
  (is-some (map-get? challenge-participants { challenge-id: challenge-id, participant: user }))
)

;; Read-only function: Get challenge statistics
(define-read-only (get-challenge-stats (challenge-id uint))
  (match (map-get? challenges { challenge-id: challenge-id })
    challenge-data
      (some {
        participants: (get participants-count challenge-data),
        completions: (get completions-count challenge-data),
        completion-rate: (if (> (get participants-count challenge-data) u0)
                            (/ (* (get completions-count challenge-data) u100) (get participants-count challenge-data))
                            u0),
        is-active: (and 
                     (is-eq (get status challenge-data) CHALLENGE-STATUS-ACTIVE)
                     (<= stacks-block-height (get end-block challenge-data))
                   ),
        time-remaining: (if (<= stacks-block-height (get end-block challenge-data))
                           (- (get end-block challenge-data) stacks-block-height)
                           u0)
      })
    none
  )
)

;; Read-only function: Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-challenges: (var-get challenge-counter),
    active-challenges: (var-get total-active-challenges),
    total-submissions: (var-get submission-counter)
  }
)

;; Read-only function: Get user progress in challenge
(define-read-only (get-user-progress (challenge-id uint) (user principal))
  (match (map-get? challenge-participants { challenge-id: challenge-id, participant: user })
    participant-data
      (match (map-get? challenges { challenge-id: challenge-id })
        challenge-data
          (some {
            current-progress: (get current-progress participant-data),
            target-metric: (get target-metric challenge-data),
            progress-percentage: (/ (* (get current-progress participant-data) u100) (get target-metric challenge-data)),
            workouts-completed: (get workouts-submitted participant-data),
            is-completed: (get is-completed participant-data),
            reward-earned: (get total-reward-earned participant-data)
          })
        none
      )
    none
  )
)

;; title: fit-challenges
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

