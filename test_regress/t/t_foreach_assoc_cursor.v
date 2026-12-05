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

// A foreach over an associative array takes the element after the current one as it starts a
// step, from the array the step sees, whatever the body changes, directly or through calls,
// handles or copies

class Holder;
  int m[int];
  function void fill(int first, int step, int n);
    m.delete();
    for (int i = 0; i < n; ++i) m[first + i * step] = i;
  endfunction
  function void del(int k);
    m.delete(k);
  endfunction
  function void ins(int k);
    m[k] = 0;
  endfunction
endclass

typedef struct packed {
  logic [64:0] hi;
  logic [32:0] mid;
  logic [30:0] lo;
} key_t;

module t;
  typedef int assoc_t[int];
  int m[int];
  string visited;

  function automatic void fill();
    m.delete();
    for (int i = 1; i <= 8; ++i) m[i * 10] = i;
    visited = "";
  endfunction
  function automatic void del_m(int k);
    m.delete(k);
  endfunction
  function automatic void ins_m(int k);
    m[k] = 0;
  endfunction
  function automatic void visit(int k);
    visited = {visited, $sformatf(" %0d", k)};
  endfunction

  // Test: delete of the current element
  function automatic void delete_current();
    fill();
    foreach (m[k]) begin
      visit(k);
      m.delete(k);
    end
    `checks(visited, " 10 20 30 40 50 60 70 80");
    `checkd(m.num(), 0);
    foreach (m[k]) visit(k);
    `checks(visited, " 10 20 30 40 50 60 70 80");
  endfunction

  // Test: delete ahead, insert ahead and insert behind, through calls
  function automatic void change_by_call();
    fill();
    foreach (m[k]) begin
      visit(k);
      if (k == 20) del_m(40);
      if (k == 50) ins_m(65);
      if (k == 60) ins_m(15);
    end
    `checks(visited, " 10 20 30 50 60 65 70 80");
    `checkd(m.num(), 9);
  endfunction

  function automatic assoc_t make_other();
    return '{5: 0, 40: 0, 95: 0};
  endfunction

  // Test: delete of every element, and assignment of other contents
  function automatic void replace_all();
    int other[int];
    fill();
    foreach (m[k]) begin
      visit(k);
      if (k == 30) m.delete();
    end
    `checks(visited, " 10 20 30 40");
    fill();
    other = '{5: 0, 40: 0, 90: 0};
    foreach (m[k]) begin
      visit(k);
      if (k == 30) m = other;
    end
    `checks(visited, " 10 20 30 40 90");
    fill();
    foreach (m[k]) begin
      visit(k);
      if (k == 30) m = make_other();
    end
    `checks(visited, " 10 20 30 40 95");
  endfunction

  // Test: change through class methods
  function automatic void change_by_method();
    Holder h = new;
    h.fill(10, 10, 8);
    visited = "";
    foreach (h.m[k]) begin
      visit(k);
      if (k == 20) h.del(40);
      if (k == 50) h.ins(65);
    end
    `checks(visited, " 10 20 30 50 60 65 70 80");
  endfunction

  // Test: a shallow copy of an object, changed in a loop over the original
  function automatic void copy_object();
    Holder h = new;
    Holder hc;
    h.fill(10, 10, 4);
    visited = "";
    foreach (h.m[k]) begin
      visit(k);
      if (k == 20) begin
        hc = new h;
        hc.del(30);
      end
    end
    foreach (hc.m[k]) visit(k);
    `checks(visited, " 10 20 30 40 10 20 40");
  endfunction

  // Test: reassigned handle, so the loop continues in another array
  function automatic void reassign_handle();
    Holder h = new;
    Holder h2 = new;
    h.fill(10, 10, 4);
    h2.fill(0, 15, 4);
    visited = "";
    foreach (h.m[k]) begin
      visit(k);
      if (k == 20) h = h2;
    end
    `checks(visited, " 10 20 30 45");
    // The only handle to a new object, which may take the freed one's storage
    h2 = null;
    h = new;
    h.fill(10, 10, 4);
    visited = "";
    foreach (h.m[k]) begin
      visit(k);
      if (k == 20) begin
        h = new;
        h.fill(0, 6, 7);
      end
    end
    `checks(visited, " 10 20 30 36");
  endfunction

  // Test: nested loops over the same array, and a copy changed in the loop
  function automatic void nested_and_copy();
    int count;
    int c[int];
    fill();
    foreach (m[i]) foreach (m[j]) ++count;
    `checkd(count, 64);
    foreach (m[i]) begin
      visit(i);
      foreach (m[j]) if ((i == 10 && j == 50) || (i == 40 && j == 70)) m.delete(j);
    end
    `checks(visited, " 10 20 30 40 60 80");
    fill();
    foreach (m[k]) begin
      visit(k);
      c = m;
      c.delete(k + 10);
    end
    `checks(visited, " 10 20 30 40 50 60 70 80");
    `checkd(c.num(), 8);
  endfunction

  // Test: string and wide keys
  function automatic void key_types();
    int sk[string];
    int wide[key_t];
    key_t key;
    sk = '{"b": 0, "d": 0, "f": 0, "h": 0};
    visited = "";
    foreach (sk[k]) begin
      visited = {visited, " ", k};
      if (k == "b") sk["e"] = 0;
      if (k == "d") sk.delete("f");
    end
    `checks(visited, " b d e h");
    for (int i = 0; i < 4; ++i) begin
      key = '{hi: 65'(i), mid: 33'(i * 7), lo: 31'(i)};
      wide[key] = i;
    end
    visited = "";
    foreach (wide[k]) begin
      visit(int'(k.lo));
      if (k.lo == 0) begin
        key = '{hi: 65'd2, mid: 33'd14, lo: 31'd2};
        wide.delete(key);
      end
    end
    `checks(visited, " 0 1 3");
  endfunction

  // Test: loops suspending between steps, interleaved over the same array
  task automatic stepper(string name, int deleteAfter);
    foreach (m[k]) begin
      visit(k);
      if (k == deleteAfter) m.delete(k + 20);
      #1;
    end
    visited = {visited, " ", name};
  endtask

  initial begin
    delete_current();
    change_by_call();
    replace_all();
    change_by_method();
    copy_object();
    reassign_handle();
    nested_and_copy();
    key_types();
    fill();
    fork
      stepper("A", 20);
      stepper("B", 50);
    join
    `checks(visited, " 10 10 20 20 30 30 50 50 60 60 80 80 A B");
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
