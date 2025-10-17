;; FitCoin Token Contract
;; Manages FIT tokens, rewards distribution, and user balances for fitness platform

;; Define contract errors
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INSUFFICIENT-BALANCE (err u101))
(define-constant ERR-INVALID-AMOUNT (err u102))
(define-constant ERR-TRANSFER-FAILED (err u103))
(define-constant ERR-MINT-FAILED (err u104))
(define-constant ERR-BURN-FAILED (err u105))
(define-constant ERR-USER-NOT-FOUND (err u106))
(define-constant ERR-DAILY-LIMIT-EXCEEDED (err u107))
(define-constant ERR-INVALID-RECIPIENT (err u108))
(define-constant ERR-REWARD-CALCULATION-FAILED (err u109))

;; Define constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant TOKEN-NAME "FitCoin")
(define-constant TOKEN-SYMBOL "FIT")
(define-constant TOKEN-DECIMALS u6)
(define-constant MAX-SUPPLY u1000000000000) ;; 1 billion tokens with 6 decimals
(define-constant DAILY-EARN-LIMIT u1000000) ;; 1000 tokens per day limit
(define-constant MIN-WORKOUT-REWARD u10000) ;; 10 tokens minimum
(define-constant MAX-WORKOUT-REWARD u50000) ;; 50 tokens maximum
(define-constant STREAK-BONUS-MULTIPLIER u125) ;; 25% bonus (125/100)

;; Define token data
(define-data-var total-supply uint u0)
(define-data-var contract-paused bool false)

;; Define user balances
(define-map token-balances 
  { user: principal } 
  { balance: uint }
)

;; Define user fitness stats
(define-map user-stats
  { user: principal }
  {
    total-earned: uint,
    workouts-completed: uint,
    current-streak: uint,
    last-workout-block: uint,
    daily-earned-today: uint,
    last-earn-block: uint,
    level: uint,
    experience-points: uint
  }
)

;; Define workout rewards tracking
(define-map workout-rewards
  { workout-id: uint }
  {
    user: principal,
    workout-type: (string-ascii 20),
    intensity: uint, ;; 1-10 scale
    duration: uint, ;; in minutes
    reward-amount: uint,
    block-height: uint,
    streak-bonus: uint
  }
)

;; Define transfer records for audit
(define-map transfer-records
  { transfer-id: uint }
  {
    from: principal,
    to: principal,
    amount: uint,
    block-height: uint,
    transfer-type: (string-ascii 20)
  }
)

;; Track counters
(define-data-var workout-counter uint u0)
(define-data-var transfer-counter uint u0)

;; Initialize contract with owner balance
(begin
  (map-set token-balances
    { user: CONTRACT-OWNER }
    { balance: u100000000 } ;; Initial 100,000 tokens for owner
  )
  (var-set total-supply u100000000)
  (map-set user-stats
    { user: CONTRACT-OWNER }
    {
      total-earned: u0,
      workouts-completed: u0,
      current-streak: u0,
      last-workout-block: u0,
      daily-earned-today: u0,
      last-earn-block: u0,
      level: u1,
      experience-points: u0
    }
  )
)

;; Public function: Transfer tokens between users
(define-public (transfer-tokens (amount uint) (recipient principal))
  (let 
    (
      (sender tx-sender)
      (sender-balance (get-balance sender))
      (transfer-id (+ (var-get transfer-counter) u1))
    )
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (not (is-eq sender recipient)) ERR-INVALID-RECIPIENT)
    (asserts! (>= sender-balance amount) ERR-INSUFFICIENT-BALANCE)
    
    ;; Update sender balance
    (map-set token-balances
      { user: sender }
      { balance: (- sender-balance amount) }
    )
    
    ;; Update recipient balance
    (map-set token-balances
      { user: recipient }
      { balance: (+ (get-balance recipient) amount) }
    )
    
    ;; Record transfer
    (map-set transfer-records
      { transfer-id: transfer-id }
      {
        from: sender,
        to: recipient,
        amount: amount,
        block-height: stacks-block-height,
        transfer-type: "user-transfer"
      }
    )
    
    (var-set transfer-counter transfer-id)
    (ok true)
  )
)

;; Public function: Reward tokens for workout completion
(define-public (reward-workout (user principal) (workout-type (string-ascii 20)) (intensity uint) (duration uint))
  (let 
    (
      (workout-id (+ (var-get workout-counter) u1))
      (base-reward (calculate-base-reward intensity duration))
      (user-data (get-user-stats user))
      (streak-bonus (calculate-streak-bonus user base-reward))
      (total-reward (+ base-reward streak-bonus))
      (current-daily-earned (get daily-earned-today user-data))
      (is-same-day (is-same-day-workout user))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (and (>= intensity u1) (<= intensity u10)) ERR-INVALID-AMOUNT)
    (asserts! (> duration u0) ERR-INVALID-AMOUNT)
    (asserts! (<= (+ current-daily-earned total-reward) DAILY-EARN-LIMIT) ERR-DAILY-LIMIT-EXCEEDED)
    
    ;; Mint tokens for reward
    (try! (mint-tokens total-reward))
    
    ;; Update user balance
    (map-set token-balances
      { user: user }
      { balance: (+ (get-balance user) total-reward) }
    )
    
    ;; Update user stats
    (map-set user-stats
      { user: user }
      (merge user-data {
        total-earned: (+ (get total-earned user-data) total-reward),
        workouts-completed: (+ (get workouts-completed user-data) u1),
        current-streak: (update-streak user),
        last-workout-block: stacks-block-height,
        daily-earned-today: (if is-same-day (+ current-daily-earned total-reward) total-reward),
        last-earn-block: stacks-block-height,
        experience-points: (+ (get experience-points user-data) (* intensity u10))
      })
    )
    
    ;; Record workout reward
    (map-set workout-rewards
      { workout-id: workout-id }
      {
        user: user,
        workout-type: workout-type,
        intensity: intensity,
        duration: duration,
        reward-amount: total-reward,
        block-height: stacks-block-height,
        streak-bonus: streak-bonus
      }
    )
    
    ;; Record transfer for audit
    (map-set transfer-records
      { transfer-id: (+ (var-get transfer-counter) u1) }
      {
        from: (as-contract tx-sender),
        to: user,
        amount: total-reward,
        block-height: stacks-block-height,
        transfer-type: "workout-reward"
      }
    )
    
    (var-set workout-counter workout-id)
    (var-set transfer-counter (+ (var-get transfer-counter) u1))
    (ok workout-id)
  )
)

;; Public function: Mint new tokens (admin only)
(define-public (mint-tokens (amount uint))
  (let ((new-total-supply (+ (var-get total-supply) amount)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (<= new-total-supply MAX-SUPPLY) ERR-MINT-FAILED)
    
    (var-set total-supply new-total-supply)
    (ok true)
  )
)

;; Public function: Burn tokens from user balance
(define-public (burn-tokens (amount uint))
  (let 
    (
      (user tx-sender)
      (user-balance (get-balance user))
    )
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= user-balance amount) ERR-INSUFFICIENT-BALANCE)
    
    ;; Update user balance
    (map-set token-balances
      { user: user }
      { balance: (- user-balance amount) }
    )
    
    ;; Update total supply
    (var-set total-supply (- (var-get total-supply) amount))
    
    ;; Record burn transaction
    (map-set transfer-records
      { transfer-id: (+ (var-get transfer-counter) u1) }
      {
        from: user,
        to: (as-contract tx-sender),
        amount: amount,
        block-height: stacks-block-height,
        transfer-type: "token-burn"
      }
    )
    
    (var-set transfer-counter (+ (var-get transfer-counter) u1))
    (ok true)
  )
)

;; Public function: Pause/unpause contract (admin only)
(define-public (set-contract-paused (paused bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set contract-paused paused)
    (ok true)
  )
)

;; Private function: Calculate base reward based on intensity and duration
(define-private (calculate-base-reward (intensity uint) (duration uint))
  (let 
    (
      (intensity-multiplier (* intensity u10)) ;; 10-100 range
      (duration-factor (if (<= duration u30) duration (* u30 u150))) ;; Cap at 30min for 150% bonus
      (base-calculation (/ (* intensity-multiplier duration-factor) u100))
      (clamped-reward (if (< base-calculation MIN-WORKOUT-REWARD) 
                         MIN-WORKOUT-REWARD 
                         (if (> base-calculation MAX-WORKOUT-REWARD) 
                             MAX-WORKOUT-REWARD 
                             base-calculation)))
    )
    clamped-reward
  )
)

;; Private function: Calculate streak bonus
(define-private (calculate-streak-bonus (user principal) (base-reward uint))
  (let 
    (
      (user-data (get-user-stats user))
      (current-streak (get current-streak user-data))
    )
    (if (>= current-streak u7)
      (/ (* base-reward (- STREAK-BONUS-MULTIPLIER u100)) u100)
      u0
    )
  )
)

;; Private function: Update user streak
(define-private (update-streak (user principal))
  (let 
    (
      (user-data (get-user-stats user))
      (last-workout (get last-workout-block user-data))
      (current-streak (get current-streak user-data))
      (blocks-since-last (- stacks-block-height last-workout))
    )
    ;; If within 24 hours (~144 blocks), increment streak, otherwise reset to 1
    (if (<= blocks-since-last u144)
      (+ current-streak u1)
      u1
    )
  )
)

;; Private function: Check if workout is on same day
(define-private (is-same-day-workout (user principal))
  (let 
    (
      (user-data (get-user-stats user))
      (last-earn-block (get last-earn-block user-data))
      (blocks-since-last (- stacks-block-height last-earn-block))
    )
    (<= blocks-since-last u144) ;; Same day if within ~24 hours
  )
)

;; Read-only function: Get user token balance
(define-read-only (get-balance (user principal))
  (default-to u0 (get balance (map-get? token-balances { user: user })))
)

;; Read-only function: Get total token supply
(define-read-only (get-total-supply)
  (var-get total-supply)
)

;; Read-only function: Get user fitness statistics
(define-read-only (get-user-stats (user principal))
  (default-to 
    { total-earned: u0, workouts-completed: u0, current-streak: u0, last-workout-block: u0, daily-earned-today: u0, last-earn-block: u0, level: u1, experience-points: u0 }
    (map-get? user-stats { user: user })
  )
)

;; Read-only function: Get workout reward details
(define-read-only (get-workout-reward (workout-id uint))
  (map-get? workout-rewards { workout-id: workout-id })
)

;; Read-only function: Get transfer record
(define-read-only (get-transfer-record (transfer-id uint))
  (map-get? transfer-records { transfer-id: transfer-id })
)

;; Read-only function: Get token information
(define-read-only (get-token-info)
  {
    name: TOKEN-NAME,
    symbol: TOKEN-SYMBOL,
    decimals: TOKEN-DECIMALS,
    total-supply: (var-get total-supply),
    max-supply: MAX-SUPPLY,
    paused: (var-get contract-paused)
  }
)

;; Read-only function: Check if user can earn today
(define-read-only (can-earn-today (user principal))
  (let 
    (
      (user-data (get-user-stats user))
      (daily-earned (get daily-earned-today user-data))
      (is-same-day (is-same-day-workout user))
    )
    (if is-same-day
      (< daily-earned DAILY-EARN-LIMIT)
      true
    )
  )
)

;; Read-only function: Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-workouts: (var-get workout-counter),
    total-transfers: (var-get transfer-counter),
    total-supply: (var-get total-supply),
    contract-paused: (var-get contract-paused)
  }
)

;; title: fit-token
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

