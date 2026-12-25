; JiffyDOS for the X16's KERNAL (issue #6): what the app adds to the user's own rom.bin in the core's memory (never to the file). Original code, no ROM content.
; app/jiffy/gen.py assembles it into app/lib/x16_jiffy_code.h: position independent, but for the calls into the KERNAL, whose places the app finds by signature (x16_jiffy.cc).
; Five calls of the KERNAL's serial.s (kernal/cbm/serial.s of X16Community/x16-rom, unchanged from R43 on) are led here:
;   jd_new   for "jsr datahi" in list1/list2: a TALK, LISTEN, UNTALK or UNLISTEN goes out, the protocol of the device is open again
;   jd_bit   for "jsr serial_delay" (A = 1) before every bit: before the last bit of a byte under ATN the host waits; a device that speaks the protocol answers by pulling DATA
;   jd_tk    for "jsr debpia" in tkatn, the loop that waits for the talker: a drive with a JiffyDOS ROM lets CLK go too early after the turnaround and is ready 540 us later
;   jd_tx    for "jsr datahi" at the start of isour: a data byte to such a device
;   jd_rx    for "jsr clkhi" at the start of serial_acptr: a data byte from such a device
; The two waits (jd_tk, and before every byte in jd_rx) are what the 1541's JiffyDOS needs and an SD2IEC does not; the times are those measured by the MEGA65's controller (iec_serial.vhdl).
; The bytes themselves are the work of the core's byte engine at $9F5C (rtl/trx/x16_jiffy.v).
.setcpu "65C02"
d1prb  = $9F00                  ; b7 DATA in, b6 CLK in, b5 DATA out, b4 CLK out, b3 ATN out (out: 1 = low)
jd_dat = $9F5C                  ; W: send, R: the byte received
jd_eoi = $9F5D                  ; W: send with EOI
jd_cs  = $9F5E                  ; W: $00 plain device, $80 it speaks the protocol, $01 receive; R: b7 busy, b6 speaks it, b1 no answer, b0 EOI
.import debpia, datahi, clkhi, serial_delay, udst, dladlh, csberr, bsour, r2d2, count
.export jd_new, jd_bit, jd_tk, jd_tx, jd_rx, jd_end
.segment "CODE"
jd_new: stz jd_cs
to_dh:  jmp datahi

jd_bit: pha
        lda count               ; 8 .. 1: the bits still to send
        dec
        bne @std
        lda d1prb
        and #$08
        beq @std                ; no ATN: a data byte to a plain device
        phx
        ldx #0                  ; CLK is low, DATA released: wait about 0.6 ms (8 MHz) for DATA to go low; a device needs 0.22 ms to notice
@ask:   bit d1prb
        bmi @no
        bit d1prb               ; twice: no glitch
        bpl @yes
@no:    pha
        pla
        nop
        nop
        dex
        bne @ask
        bra @out
@yes:   lda #16                 ; it lets go after 0.1 ms or a little more: wait, but not for ever
@let:   bit d1prb
        bmi @is
        dex
        bne @let
        dec
        bne @let
        bra @out
@is:    lda #$80
        sta jd_cs
@out:   plx
@std:   pla
        jmp serial_delay

jd_tk:  jsr debpia
        bmi @ret                ; CLK still high: the loop goes on
        bit jd_cs
        bvc @ok
        lda #14                 ; 0.84 ms at 8 MHz, 0.67 ms at 10 MHz
        jsr serial_delay
@ok:    lda #0                  ; "CLK is low"
@ret:   rts

jd_tx:  bit jd_cs
        bvc to_dh
        lda d1prb
        and #$08
        bne to_dh               ; commands under ATN go the plain way
        pla
        pla                     ; not back into isour, but to its caller
        lda bsour
        bit r2d2
        bmi @eoi
        sta jd_dat
        bra @wait
@eoi:   sta jd_eoi
@wait:  cli                     ; the engine keeps the time: interrupts may come
@busy:  bit jd_cs
        bmi @busy
        rts

jd_rx:  jsr clkhi
        bit jd_cs
        bvc @ret
        pla
        pla                     ; not back into serial_acptr, but to its caller
        cli
@rdy:   bit d1prb
        bvc @rdy                ; CLK low: no byte yet
        bit d1prb
        bvc @rdy
        lda #85                 ; the drive has let CLK go, but looks at DATA only 37 us later: 42 us at 10 MHz, 53 at 8 MHz
@pause: dec
        bne @pause
        lda #$01
        sta jd_cs
@busy:  bit jd_cs
        bmi @busy
        lda jd_cs
        lsr
        and #$01
        bne @err
        bcc @ok
        lda #$40                ; EOI: the status, and the lines let go as after a plain last byte
        jsr udst
        jsr dladlh
@ok:    lda jd_dat
        clc
@ret:   rts
@err:   lda #$02                ; read timeout, as serial_acptr says it
        jmp csberr
jd_end:
