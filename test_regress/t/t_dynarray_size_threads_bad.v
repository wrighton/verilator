// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define STRINGIFY(x) `"x`"
// verilog_format: on

class Cls;
  int seen[3] = '{9, 9, 9};
  function void take(int arg[3]);
    seen = arg;
  endfunction
endclass

module t;
  bit clk;
  int which;
  int fd;
  int qa[$];
  int qb[$];
  int qn[$][$];
  int qw[$][2];
  int a[0:4] = '{1, 2, 3, 4, 5};
  int b[0:4] = '{6, 7, 8, 9, 10};
  int n[2][3] = '{'{7, 7, 7}, '{8, 8, 8}};
  int w[1024][2];
  int m[string][3];
  int r[0:3] = '{11, 12, 13, 14};
  int e[0:2][3] = '{'{1, 1, 1}, '{2, 2, 2}, '{3, 3, 3}};
  Cls c;

  initial begin
    if (!$value$plusargs("W=%d", which)) which = 0;
    // The failing process writes its target to this file, which shows it unchanged
    fd = $fopen($sformatf("%s/values_%0d.log", `STRINGIFY(`TEST_OBJ_DIR), which), "w");
    qa = {10, 11, 12};
    qb = {20, 21, 22};
    qn = '{'{1, 2, 3}, '{4, 5, 6}};
    repeat (which == 4 ? 1023 : 1024) qw.push_back('{3, 4});
    for (int i = 0; i < 1024; ++i) w[i] = '{5, 6};
    c = new;
    // Each process assigns a queue of the wrong size in its own run
    if (which == 0) qa.pop_back();
    else if (which == 1) qb.push_back(23);
    else qn[1].pop_back();
    #1 clk = 1;
    #1 $write("Not stopped %0d %0d %0d\n", a[1] + b[1], n[1][1] + c.seen[1], w[1][1] + m.size());
    $finish;
  end

  always @(posedge clk) begin
    a[1:3] = qa;  // IEEE 1800-2023 7.6 requires matching sizes
    if (which == 0) $fwrite(fd, "a %p\n", a);
  end

  always @(posedge clk) begin
    b[1:3] = qb;  // IEEE 1800-2023 7.6 requires matching sizes
    if (which == 1) $fwrite(fd, "b %p\n", b);
  end

  // An inner dimension of the wrong size
  always @(posedge clk)
    if (which == 2) begin
      n = qn;
      $fwrite(fd, "n %p\n", n);
    end

  // A queue passed as an argument
  always @(posedge clk)
    if (which == 3) begin
      c.take(qn[1]);
      $fwrite(fd, "seen %p\n", c.seen);
    end

  // A large target
  always @(posedge clk)
    if (which == 4) begin
      w = qw;
      $fwrite(fd, "w %0d %0d\n", w[0][0], w[1023][1]);
    end

  // A slice assigned a concatenation of queues, which is read once
  always @(posedge clk)
    if (which == 6) begin
      r[1:2] = {qa, qb};
      $fwrite(fd, "r %p\n", r);
    end

  // A slice with an inner dimension of the wrong size
  always @(posedge clk)
    if (which == 7) begin
      e[0:1] = qn;
      $fwrite(fd, "e %p\n", e);
    end

  // An associative array element
  always @(posedge clk)
    if (which == 5) begin
      m["k"] = qn[1];
      $fwrite(fd, "m %0d\n", m.size());
    end

endmodule
