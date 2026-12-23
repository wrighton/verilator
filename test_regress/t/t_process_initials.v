// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each initial block is a process, also if it does not wait (IEEE 1800-2023 9.2.1, 9.7)

// Of several instances, only one ends its fork
module sub #(
    parameter int ID = 0
);
  int n = 0;
  initial begin
    fork
      begin
        automatic process p = process::self();
        #5 n += ID;
      end
    join_none
    if (ID == 2) disable fork;
  end
endmodule

// Kills the process that logic which runs only at the start took as its own
module kills;
  // verilator no_inline_module
  process p_logic;
  int in, out;
  always_comb begin
    in = 5;
    out = in + 1;
    p_logic = process::self();
  end
  initial if (p_logic != null) p_logic.kill();
endmodule
module killed;
  // verilator no_inline_module
  process p;
  int n = 0;
  initial begin
    p = process::self();
    ++n;
  end
  initial ++n;
endmodule

module t;
  // Ended by kill(), what it forked too, but nothing of the others
  int n_killed = 0, n_kept = 0;
  process p_killed, p_kept;
  initial begin
    p_killed = process::self();
    fork
      #5 ++n_killed;
    join_none
  end
  initial begin
    p_kept = process::self();
    fork
      #5 ++n_kept;
    join_none
  end
  initial begin
    fork
      begin
        automatic process p = process::self();
        #5 n_kept += 10;
      end
    join_none
  end
  initial #2 p_killed.kill();

  // 'disable fork' in one of them
  int n_forked = 0, n_disabled = 0;
  initial begin
    fork
      begin
        automatic process p = process::self();
        #5 ++n_forked;
      end
    join_none
  end
  initial begin
    fork
      #5 ++n_disabled;
    join_none
    disable fork;
  end

  // One that ends itself
  int n_self = 0, n_next = 0;
  initial begin
    automatic process p = process::self();
    p.kill();
    ++n_self;
  end
  initial begin
    automatic process p = process::self();
    ++n_next;
  end

  // Random state, set by each
  int unsigned r_first, r_second;
  initial begin
    automatic process p = process::self();
    p.srandom(5);
    r_first = $urandom;
  end
  initial begin
    automatic process p = process::self();
    p.srandom(5);
    r_second = $urandom;
  end

  // Known limit: one that does not set it goes on with the state the one before left, where each
  // is to have its own (IEEE 1800-2023 18.14.1). So a seed gives the values it always gave.
  int unsigned r_ahead, r_next, r_plain;
  initial begin
    automatic process p = process::self();
    p.srandom(7);
    r_ahead = $urandom;
    r_ahead = $urandom;
    p.srandom(7);
    r_next = $urandom;
  end
  initial r_plain = $urandom;
  int unsigned s_next, s_process;
  initial begin
    automatic process p = process::self();
    p.srandom(7);
    s_next = $urandom;
  end
  initial begin
    automatic process p = process::self();
    s_process = $urandom;
  end

  sub #(1) sub1 ();
  sub #(2) sub2 ();
  sub #(3) sub3 ();

  killed killed1 ();
  kills kills1 ();
  killed killed2 ();

  // In the order of the source here, and those that wait last
  string order = "";
  initial begin
    order = {order, "f"};
    #1 order = {order, "g"};
  end
  initial order = {order, "a"};
  initial begin
    automatic process p = process::self();
    order = {order, "b"};
  end
  initial order = {order, "c"};
  initial begin
    order = {order, "d"};
    disable fork;
  end
  initial order = {order, "e"};

  initial begin
    #10;
    `checkd(n_killed, 0);
    `checkd(n_kept, 11);
    `checkd(p_killed == p_kept, 1'b0);
    `checkd(n_forked, 1);
    `checkd(n_disabled, 0);
    `checkd(n_self, 0);
    `checkd(n_next, 1);
    `checkd(r_first, r_second);
    `checkd(killed1.n, 2);
    `checkd(killed2.n, 2);
    `checkd(sub1.n, 1);
    `checkd(sub2.n, 0);
    `checkd(sub3.n, 3);
`ifdef VERILATOR
    `checkd(r_plain, r_ahead);
    `checkd(s_process, r_ahead);
    `checkd(s_next, r_next);
    `checks(order, "abcdefg");
`endif
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
