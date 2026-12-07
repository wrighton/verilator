// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A wait on a call that creates a handle and reads through it

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  class Cls;
    int x;
    int touched;
    Cls next;
    virtual function int get();
      return x;
    endfunction
    function void touch();
      ++touched;
    endfunction
  endclass

  class SubCls extends Cls;
    virtual function int get();
      return x + 1;
    endfunction
  endclass

  int local_in = 0;
  bit local_woke = 0;

  function automatic int local_x();
    Cls lp;
    lp = new;
    return lp.x + local_in;
  endfunction

  initial wait (local_x() == 3) local_woke = 1;
  initial #1 local_in = 3;

  // Beside such a handle, a null handle the condition only reads must not fault
  Cls n;
  bit n_woke = 0;

  function automatic int local_plus_n();
    Cls lp;
    lp = new;
    return lp.x + n.x;
  endfunction

  initial wait (local_plus_n() == 4) n_woke = 1;
  initial begin
    #2 n = new;
    #1 n.x = 4;
  end

  // True at the first check, so it does not wait
  bit now_woke = 0;

  function automatic int local_zero();
    Cls lp;
    lp = new;
    return lp.x;
  endfunction

  initial begin
    wait (local_zero() == 0);
    now_woke = 1;
  end

  // A handle the condition writes a member through, or reads before writing, is still checked
  Cls gp;
  int g_in = 0;
  bit member_woke = 0;
  bit read_woke = 0;

  function automatic int member_write();
    gp.next = null;
    return gp.x + g_in;
  endfunction

  function automatic int read_then_write();
    int r;
    r = gp.x;
    if (r == 99) gp = new;
    return r + g_in;
  endfunction

  // A user variable the condition copies a null handle to is still checked, so not read while
  // null
  Cls gu;

  function automatic int user_set();
    gu = gp;
    return gu.x + g_in;
  endfunction

  bit user_woke = 0;

  initial wait (user_set() == 2) user_woke = 1;

  // A user variable the condition sets only conditionally is still checked, so not read while
  // null
  Cls gc;
  bit c_flag = 0;

  function automatic int cond_set();
    int r;
    if (c_flag) gc = new;
    r = gc.x;
    return r + g_in;
  endfunction

  initial wait (cond_set() == 9);
  initial #4 c_flag = 0;

  // A user variable the condition reads, then sets, is still checked
  bit read_set_woke = 0;

  Cls gr;

  function automatic int read_then_set();
    int r;
    r = gr.x;
    gr = new;
    return r + g_in;
  endfunction

  initial wait (read_then_set() == 2) read_set_woke = 1;

  // A user variable, or a static local, the condition sets before reading it
  Cls gw;
  bit wbr_woke = 0;
  bit static_woke = 0;

  function automatic int write_before_read();
    gw = new;
    return gw.x + g_in;
  endfunction

  function static int static_local();
    Cls lp;
    lp = new;
    return lp.x + g_in;
  endfunction

  // A static local the condition creates if null
  bit lazy_woke = 0;

  function static int lazy_local();
    Cls lp;
    if (lp == null) lp = new;
    return lp.x + g_in;
  endfunction

  initial wait (lazy_local() == 2) lazy_woke = 1;
  initial wait (write_before_read() == 2) wbr_woke = 1;
  initial wait (static_local() == 2) static_woke = 1;

  initial wait (member_write() == 2) member_woke = 1;
  initial wait (read_then_write() == 2) read_woke = 1;
  // Methods called through a handle the condition copies
  bit method_woke = 0;
  bit touch_woke = 0;

  function automatic int method_read();
    Cls lp;
    lp = gp;
    return lp.get() + g_in;
  endfunction

  function automatic int method_stmt();
    Cls lp;
    lp = gp;
    lp.touch();
    return lp.x + g_in;
  endfunction

  initial wait (method_read() == 2) method_woke = 1;
  initial wait (method_stmt() == 2) touch_woke = 1;

  // A chain of handles the condition copies
  Cls gch;
  bit chain_woke = 0;

  function automatic int chain_read();
    Cls lp;
    lp = gch;
    return lp.next.x + g_in;
  endfunction

  initial wait (chain_read() == 2) chain_woke = 1;
  initial begin
    #1 gch = new;
    #2 gch.next = new;
  end

  // A condition true of the value read while the handle is null waits for the handle
  Cls gz;
  time zero_time = 0;

  function automatic int zero_read();
    Cls lp;
    lp = gz;
    return lp.x;
  endfunction

  initial begin
    wait (zero_read() == 0);
    zero_time = $time;
  end
  initial #3 gz = new;

  // A later wait on a handle that became null since an earlier wait does not wake
  Cls gs;
  int rewaits = 0;

  function automatic int rewait_read();
    Cls lp;
    lp = gs;
    return lp.x;
  endfunction

  initial begin
    gs = new;
    repeat (2) begin
      wait (rewait_read() == 0);
      ++rewaits;
      gs = null;
    end
  end

  // While the handle is null, the condition runs none of its statements
  Cls hs;
  int side_in = 0;
  bit side_woke = 0;
  int side_cnt = 0;

  function automatic int side_wake();
    side_cnt = side_cnt + 1;
    return hs.x + side_cnt;
  endfunction

  initial wait (side_wake() == 3) side_woke = 1;
  int side_at1;
  initial begin
    #1 side_at1 = side_cnt;
    hs = new;
    #1 side_in = 2;
    #1 side_in = 3;
  end

  Cls hb;
  int before_in = 0;
  int before_cnt = 0;

  function automatic int side_before();
    before_cnt = before_cnt + 1;
    return hb.x + before_in;
  endfunction

  initial wait (side_before() == 2);
  int before_at1;
  initial begin
    #1 before_at1 = before_cnt;
    hb = new;
    #1 before_in = 2;
  end

  Cls ha;
  int after_in = 0;
  int after_cnt = 0;

  function automatic int side_after();
    int r;
    r = ha.x + after_in;
    after_cnt = after_cnt + 1;
    return r;
  endfunction

  initial wait (side_after() == 2);
  int after_at1;
  initial begin
    #1 after_at1 = after_cnt;
    ha = new;
    #1 after_in = 2;
  end

  Cls hw;
  int write_in = 0;
  int write_cnt = 0;

  function automatic int side_write();
    hw.next = null;
    write_cnt = write_cnt + 1;
    return hw.x + write_in;
  endfunction

  initial wait (side_write() == 2);
  int write_at1;
  initial begin
    #1 write_at1 = write_cnt;
    hw = new;
    #1 write_in = 2;
  end

  // Nor its statements after reading through a null handle it copies
  Cls hq;
  int hit_in = 0;
  int hit_cnt = 0;
  bit hit_woke = 0;

  function automatic int after_hit();
    Cls lp;
    int r;
    lp = hq;
    r = lp.x;
    hit_cnt = hit_cnt + 1;
    return r + hit_in;
  endfunction

  initial wait (after_hit() == 2) hit_woke = 1;
  int hit_at1;
  initial begin
    #1 hit_at1 = hit_cnt;
    hq = new;
    #1 hit_in = 2;
  end

  // A member the condition sets before reading through it
  Cls hm;
  int member_in = 0;
  bit member_set_woke = 0;

  function automatic int member_set();
    hm.next = new;
    return hm.next.x + member_in;
  endfunction

  initial wait (member_set() == 2) member_set_woke = 1;
  initial begin
    #1 hm = new;
    #1 member_in = 2;
  end

  // A local the condition creates once, read after a handle that is null at first
  Cls hl;
  int lazy_in = 0;
  bit lazy_after_woke = 0;

  function automatic int lazy_after();
    Cls lp;
    int r;
    r = hl.x;
    if (lp == null) lp = new;
    lp.x = lp.x + 1;
    return lp.x + r + lazy_in;
  endfunction

  initial wait (lazy_after() == 3) lazy_after_woke = 1;
  initial begin
    #1 hl = new;
    #1 lazy_in = 2;
  end

  // Likewise for an event control
  int changes = 0;

  function automatic int change_read();
    Cls lp;
    lp = gz;
    return lp.x;
  endfunction

  initial forever @(change_read())++changes;

  // Likewise for an always block
  Cls gal;
  int always_in = 0;
  int always_changes = 0;

  function automatic int always_read();
    Cls lp;
    lp = gal;
    return lp.x + always_in;
  endfunction

  always @(always_read())++always_changes;
  initial begin
    #1 gal = new;
    #1 always_in = 2;
    #1 always_in = 3;
  end

  // An event control on a value that never changes does not fire
  Cls gk = new;
  int kept_changes = 0;

  function automatic int kept_read();
    Cls lp;
    lp = gk;
    return lp.x + 5;
  endfunction

  initial forever @(kept_read())++kept_changes;
  initial begin
    #4 gz.x = 1;
    #1 gz.x = 2;
  end

  // Handles of an array the condition checks itself before reading through them, some never
  // set, do not keep it from waking
  Cls garr[3];
  int arr_in = 0;
  bit arr_woke = 0;
  int arr_changes = 0;

  function automatic int arr_sum();
    int s = 0;
    foreach (garr[i]) s += (garr[i] != null) ? garr[i].x : 0;
    return s + arr_in;
  endfunction

  initial begin
    wait (arr_sum() == 2);
    arr_woke = 1;
  end
  initial forever @(arr_sum())++arr_changes;
  initial begin
    #1 garr[1] = new;
    garr[1].x = 1;
    #1 arr_in = 1;
    #1 arr_in = 3;
  end

  // An operand deciding whether a later one runs, reading a local the condition sets, is
  // read where the condition reads it
  Cls gso = new;
  Cls gto = new;
  bit set_or_woke = 0;
  int set_and_changes = 0;

  function automatic int set_or();
    Cls lp;
    lp = gso;
    return (lp.x == 1 || gto.x == 2) ? 1 : 0;
  endfunction

  function automatic int set_and();
    Cls lp;
    lp = gso;
    return (lp.x == 1 && gto.x == 0) ? 1 : 0;
  endfunction

  initial begin
    wait (set_or() == 1);
    set_or_woke = 1;
  end
  initial forever @(set_and())++set_and_changes;
  initial begin
    #1 gso.x = 1;
    #1 gso.x = 2;
  end

  // Nor the call in an operand deciding whether a later one reading through the handle runs
  Cls gq;
  int and_calls = 0;
  int or_calls = 0;
  int cond_calls = 0;
  bit and_woke = 0;
  bit or_woke = 0;
  bit cond_woke = 0;
  int and_at1 = -1;
  int or_at1 = -1;
  int cond_at1 = -1;

  function automatic bit and_first();
    ++and_calls;
    return 1'b1;
  endfunction

  function automatic bit or_first();
    ++or_calls;
    return 1'b0;
  endfunction

  function automatic int cond_first();
    ++cond_calls;
    return 1;
  endfunction

  initial begin
    wait (and_first() && gq.x == 3);
    and_woke = 1;
  end
  initial begin
    wait (or_first() || gq.x == 3);
    or_woke = 1;
  end
  initial begin
    wait ((cond_first() > 0) ? gq.x == 3 : 1'b0);
    cond_woke = 1;
  end
  initial begin
    #1 and_at1 = and_calls;
    or_at1 = or_calls;
    cond_at1 = cond_calls;
    #1 gq = new;
    #1 gq.x = 3;
  end

  initial begin
    #1 gp = new;
    gr = new;
    #1 g_in = 2;
  end

  initial begin
    #10;
    `checkd(local_woke, 1'b1);
    `checkd(n_woke, 1'b1);
    `checkd(now_woke, 1'b1);
    `checkd(member_woke, 1'b1);
    `checkd(read_woke, 1'b1);
    `checkd(user_woke, 1'b1);
    `checkd(method_woke, 1'b1);
    `checkd(touch_woke, 1'b1);
    `checkd(chain_woke, 1'b1);
    `checkd(rewaits, 1);
    `checkd(zero_time, 3);
    `checkd(changes, 2);
    `checkd(kept_changes, 0);
    `checkd(always_changes, 2);
    `checkd(side_woke, 1'b1);
    `checkd(side_at1, 0);
    `checkd(before_at1, 0);
    `checkd(after_at1, 0);
    `checkd(write_at1, 0);
    `checkd(hit_at1, 0);
    `checkd(hit_woke, 1'b1);
    `checkd(member_set_woke, 1'b1);
    `checkd(lazy_after_woke, 1'b1);
    `checkd(read_set_woke, 1'b1);
    `checkd(wbr_woke, 1'b1);
    `checkd(static_woke, 1'b1);
    `checkd(lazy_woke, 1'b1);
    `checkd(arr_woke, 1'b1);
    `checkd(set_or_woke, 1'b1);
    `checkd(set_and_changes, 2);
    `checkd(and_at1, 0);
    `checkd(or_at1, 0);
    `checkd(cond_at1, 0);
    `checkd(and_woke, 1'b1);
    `checkd(or_woke, 1'b1);
    `checkd(cond_woke, 1'b1);
    `checkd(arr_changes, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
