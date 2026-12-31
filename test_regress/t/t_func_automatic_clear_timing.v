// DESCRIPTION: Verilator: Automatic variables of functions inlined in class methods
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2025 Augustin Fabre
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  function automatic string t_string();
    string x;
    x = {x, "s"};
    return x;
  endfunction

  // Calls of a function inlined in a class method, made recursively from the function
  class ClsName;
    function void name(int n, output string s);
      t_describe(this, n, s);
    endfunction
  endclass

  function automatic void t_describe(ClsName c, int n, output string s);
    string inner;
    s = $sformatf("n%0d", n);
    if (n > 0) begin
      c.name(n - 1, inner);
      s = {s, ":", inner, ":", s};
    end
  endfunction

  // Calls of a function inlined in a loop of a class method
  class ClsLoop;
    function string run();
      string r;
      for (int i = 0; i < 3; ++i) r = {r, t_string()};
      return r;
    endfunction
  endclass

  // The variables of a call inlined in a class method, used only in one branch, are reset and
  // made in that branch
  function automatic int t_branchy(int sel, int n);
    int r;
    int cnt;
    int acc;
    string s;
    if (sel == 0) begin
      cnt += n;
      r = cnt;
    end
    else begin
      for (int i = 0; i < n; ++i) begin
        s = $sformatf("%0d", i);
        if (i > 0) acc += s.len();
      end
      r = acc;
    end
    return r;
  endfunction

  // Resets that stay where they are (of an output, reset again, used in two branches, or
  // assigned to an element), and one moved into an 'else' branch
  function automatic void t_kept(int sel, output int o, output int p);
    int twice = 1;
    int arr[3];
    string other;
    int both;
    twice = 2;
    arr[2] = 1;
    o = 0;
    if (sel == 0) begin
      arr[sel] = arr[sel] + 3;
      if (twice == 2) both = 1;
      o = twice + arr[0] + both;
    end
    if (sel == 1) p = arr[1] + 4 + both;
    else p = arr[2] + 5;
    if (sel == 2) begin
      p = 7;
    end
    else begin
      other = $sformatf("%0d", sel);
      p = p + other.len();
    end
  endfunction

  class ClsBranchy;
    function int run(int sel, int n);
      int r = 0;
      // Each call starts with its variables reset
      for (int k = 0; k < 2; ++k) begin
        string t;
        t = $sformatf("%0d", k + n);
        r += t_branchy(sel, n) + t.len();
      end
      // A variable used only in a branch in a loop stays in the function
      for (int k = 0; k < n; ++k) begin
        if (k == 1) begin
          string u;
          u = $sformatf("%0d", k);
          r += u.len();
        end
      end
      return r;
    endfunction
    function int kept(int sel);
      int o;
      int p;
      int r = 0;
      // Each call starts with its variables reset
      t_kept(sel, o, p);
      r += o * 10 + p;
      t_kept(sel, o, p);
      r += o * 10 + p;
      if (sel == 0) r += t_branchy(1, 2) * 1000;
      return r;
    endfunction
  endclass

  // A call of a function inlined in a class method, after all its paths have returned
  class ClsDead;
    int m_x = 1;
    function int pick(int k);
      case (k)
        1: return 1;
        default: return 2;
      endcase
      if (t_string() == "s") m_x = 5;
      return 0;
    endfunction
  endclass

  // A call of a function inlined in a wait condition of a class task
  function automatic int t_twice(int n);
    int r;
    r = 2 * n;
    return r;
  endfunction

  class ClsWait;
    int m_x;
    task wait_x();
      wait (m_x > 0 && t_twice(m_x) == 6);
    endtask
  endclass

  task automatic t_wait_inlined();
    ClsWait c = new;
    fork
      c.wait_x();
      begin
        #1 c.m_x = 3;
      end
    join
    `checkh(c.m_x, 3);
  endtask

  // Calls of a task inlined in a class task, running at the same time on one object
  task automatic t_delayed_copy(string in, int n, output string out, output int m);
    #1;
    out = in;
    m = n;
  endtask

  class ClsCopy;
    task copy(string in, int n, output string out, output int m);
      t_delayed_copy(in, n, out, m);
    endtask
  endclass

  task automatic t_copy_concurrent();
    ClsCopy c = new;
    string out1, out2;
    int m1, m2;
    fork
      c.copy("a", 2, out1, m1);
      c.copy("b", 1, out2, m2);
    join
    `checks(out1, "a");
    `checks(out2, "b");
    `checkh(m1, 2);
    `checkh(m2, 1);
  endtask

  function automatic void main();
    begin
      ClsBranchy c = new;
      `checkh(c.run(0, 5), 13);
      `checkh(c.run(1, 12), 31);
      `checkh(c.kept(0), 2 * (60 + 7) + 1000);
      `checkh(c.kept(1), 2 * 5);
    end

    begin
      ClsDead c = new;
      `checkh(c.pick(3), 2);
      `checkh(c.m_x, 1);
    end

    begin
      ClsLoop c = new;
      `checks(c.run(), "sss");
    end

    begin
      ClsName c = new;
      string s;
      c.name(2, s);
      `checks(s, "n2:n1:n0:n1:n2");
    end
  endfunction

  initial begin
    main();
    t_copy_concurrent();
    t_wait_inlined();
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
