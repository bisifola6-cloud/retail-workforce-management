;; Workforce Scheduling Contract
;; Manages employee schedules, time tracking, demand forecasting, and compliance for retail workforce management

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-EMPLOYEE-NOT-FOUND (err u101))
(define-constant ERR-SHIFT-NOT-FOUND (err u102))
(define-constant ERR-INVALID-SCHEDULE (err u103))
(define-constant ERR-SCHEDULE-CONFLICT (err u104))

;; Data Variables
(define-data-var next-employee-id uint u1)
(define-data-var next-shift-id uint u1)
(define-data-var next-timesheet-id uint u1)

;; Data Maps
(define-map Employees
    { employee-id: uint }
    {
        name: (string-ascii 50),
        role: (string-ascii 30),
        hourly-rate: uint,
        max-hours-week: uint,
        status: (string-ascii 20)
    }
)

(define-map Shifts
    { shift-id: uint }
    {
        employee-id: uint,
        start-time: uint,
        end-time: uint,
        department: (string-ascii 30),
        scheduled-date: uint,
        status: (string-ascii 20)
    }
)

(define-map Timesheets
    { timesheet-id: uint }
    {
        employee-id: uint,
        shift-id: uint,
        clock-in: uint,
        clock-out: (optional uint),
        break-minutes: uint,
        approved: bool
    }
)

(define-map DemandForecast
    { department: (string-ascii 30), date: uint }
    {
        predicted-traffic: uint,
        required-staff: uint,
        optimal-coverage: uint
    }
)

(define-map ComplianceChecks
    { employee-id: uint, week-start: uint }
    {
        total-hours: uint,
        overtime-hours: uint,
        break-violations: uint,
        compliant: bool
    }
)

;; Authorization check
(define-private (is-authorized)
    (is-eq tx-sender CONTRACT-OWNER)
)

;; Add new employee
(define-public (add-employee (name (string-ascii 50)) (role (string-ascii 30)) (hourly-rate uint) (max-hours uint))
    (let ((employee-id (var-get next-employee-id)))
        (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
        (map-set Employees
            { employee-id: employee-id }
            {
                name: name,
                role: role,
                hourly-rate: hourly-rate,
                max-hours-week: max-hours,
                status: "active"
            }
        )
        (var-set next-employee-id (+ employee-id u1))
        (ok employee-id)
    )
)

;; Schedule shift
(define-public (schedule-shift (employee-id uint) (start-time uint) (end-time uint) (department (string-ascii 30)) (date uint))
    (let ((shift-id (var-get next-shift-id)))
        (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
        (asserts! (is-some (map-get? Employees { employee-id: employee-id })) ERR-EMPLOYEE-NOT-FOUND)
        (asserts! (< start-time end-time) ERR-INVALID-SCHEDULE)
        (map-set Shifts
            { shift-id: shift-id }
            {
                employee-id: employee-id,
                start-time: start-time,
                end-time: end-time,
                department: department,
                scheduled-date: date,
                status: "scheduled"
            }
        )
        (var-set next-shift-id (+ shift-id u1))
        (ok shift-id)
    )
)

;; Clock in for shift
(define-public (clock-in (employee-id uint) (shift-id uint))
    (let (
        (timesheet-id (var-get next-timesheet-id))
        (shift (unwrap! (map-get? Shifts { shift-id: shift-id }) ERR-SHIFT-NOT-FOUND))
    )
        (asserts! (is-eq employee-id (get employee-id shift)) ERR-NOT-AUTHORIZED)
        (map-set Timesheets
            { timesheet-id: timesheet-id }
            {
                employee-id: employee-id,
                shift-id: shift-id,
                clock-in: burn-block-height,
                clock-out: none,
                break-minutes: u0,
                approved: false
            }
        )
        (map-set Shifts
            { shift-id: shift-id }
            (merge shift { status: "in-progress" })
        )
        (var-set next-timesheet-id (+ timesheet-id u1))
        (ok timesheet-id)
    )
)

;; Clock out from shift
(define-public (clock-out (timesheet-id uint) (break-minutes uint))
    (let ((timesheet (unwrap! (map-get? Timesheets { timesheet-id: timesheet-id }) ERR-SHIFT-NOT-FOUND)))
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (is-none (get clock-out timesheet)) ERR-INVALID-SCHEDULE)
        (map-set Timesheets
            { timesheet-id: timesheet-id }
            (merge timesheet { 
                clock-out: (some burn-block-height),
                break-minutes: break-minutes
            })
        )
        (ok true)
    )
)

;; Set demand forecast
(define-public (set-demand-forecast (department (string-ascii 30)) (date uint) (traffic uint) (required-staff uint))
    (begin
        (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
        (map-set DemandForecast
            { department: department, date: date }
            {
                predicted-traffic: traffic,
                required-staff: required-staff,
                optimal-coverage: (/ (* required-staff u120) u100)
            }
        )
        (ok true)
    )
)

;; Calculate weekly hours for compliance
(define-public (calculate-weekly-compliance (employee-id uint) (week-start uint) (total-hours uint))
    (let (
        (employee (unwrap! (map-get? Employees { employee-id: employee-id }) ERR-EMPLOYEE-NOT-FOUND))
        (max-hours (get max-hours-week employee))
        (overtime (if (> total-hours max-hours) (- total-hours max-hours) u0))
    )
        (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
        (map-set ComplianceChecks
            { employee-id: employee-id, week-start: week-start }
            {
                total-hours: total-hours,
                overtime-hours: overtime,
                break-violations: u0,
                compliant: (<= total-hours (/ (* max-hours u110) u100))
            }
        )
        (ok (< overtime u8))
    )
)

;; Get employee details
(define-read-only (get-employee (employee-id uint))
    (map-get? Employees { employee-id: employee-id })
)

;; Get shift details
(define-read-only (get-shift (shift-id uint))
    (map-get? Shifts { shift-id: shift-id })
)

;; Get timesheet details
(define-read-only (get-timesheet (timesheet-id uint))
    (map-get? Timesheets { timesheet-id: timesheet-id })
)

;; Get demand forecast
(define-read-only (get-demand-forecast (department (string-ascii 30)) (date uint))
    (map-get? DemandForecast { department: department, date: date })
)

;; Get compliance status
(define-read-only (get-compliance-status (employee-id uint) (week-start uint))
    (map-get? ComplianceChecks { employee-id: employee-id, week-start: week-start })
)

;; Update shift status
(define-public (update-shift-status (shift-id uint) (new-status (string-ascii 20)))
    (let ((shift (unwrap! (map-get? Shifts { shift-id: shift-id }) ERR-SHIFT-NOT-FOUND)))
        (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
        (map-set Shifts
            { shift-id: shift-id }
            (merge shift { status: new-status })
        )
        (ok true)
    )
)


;; title: workforce-scheduling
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

