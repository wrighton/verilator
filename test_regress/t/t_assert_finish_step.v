// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An assertion or other check, one of 'kind', fails at the clock at which a process, before or
// after it in the text, runs $finish

module t;
  bit clk = 0;
  int cyc = 0;
  int kind = 0;
  bit last = 0;  // The last of the processes running $finish does
  int value = 0;

  initial begin
    void'($value$plusargs("kind=%d", kind));
    last = $test$plusargs("last") != 0;
  end

  always #5 clk = ~clk;
  always @(posedge clk) cyc <= cyc + 1;

  wire ending = cyc == 3;
  wire [31:0] now = ending ? kind : 0;  // The kind that fails now

  task report;
    $error("Fails");
  endtask

  always @(posedge clk) if (ending && !last) $finish;

  // Concurrent
  assert property (@(posedge clk) now != 1);
  assert property (@(posedge clk) now != 2)
  else $error("Fails");
  assert property (@(posedge clk) now != 3)
  else $fatal(1, "Fails");
  assert property (@(posedge clk) now != 4)
  else $stop;
  assert property (@(posedge clk) now != 5)
  else begin : named
    $error("Fails");
  end
  assert property (@(posedge clk) now != 6)
  else begin
    for (int i = 0; i < 2; ++i) $display("i=%0d", i);
    $error("Fails");
  end
  assert property (@(posedge clk) now != 7)
  else $error("Fails after %0d", $past(cyc));
  assert property (@(posedge clk) now != 8)
  else report();
  assert property (@(posedge clk) cyc == 1 |-> ##2 now != 9)
  else $error("Fails");
  assume property (@(posedge clk) now != 10)
  else $error("Fails");
  cover property (@(posedge clk) now == 11) $error("Fails");

  // Procedural concurrent
  always @(posedge clk) begin
    value <= cyc;
    assert property (now != 12)
    else $error("Fails");
    if (cyc != 0) begin
      assert property (now != 13);
    end
    assert property (cyc == 1 |-> ##2 now != 14)
    else $error("Fails");
  end
  // Its process runs $finish only after it
  always @(posedge clk) begin
    assert property (now != 15)
    else $error("Fails");
    if (now == 15) $finish;
  end

  // Deferred
  always @(posedge clk) begin
    assert #0 (now != 16)
    else $error("Fails");
    assert final (now != 17)
    else $error("Fails");
  end
  always @(posedge clk) begin
    if (now == 18) begin
      unique case (cyc)
        1: value <= 1;
        2: value <= 2;
      endcase
    end
    if (now == 19) begin
      priority if (cyc == 1) value <= 1;
      else if (cyc == 2) value <= 2;
    end
  end

  // Not deferred, in another process than the $finish
  always @(posedge clk) begin
    assert (now != 20)
    else $error("Fails");
    if (now == 21) report();
    if (now == 22) $fatal(1, "Fails");
  end
  // Leaves its action
  always @(posedge clk) begin : block
    assert property (now != 23)
    else begin
      $error("Fails");
      disable block;
    end
  end
  // Also the action of another assertion runs $finish
  cover property (@(posedge clk) now == 24) $finish;
  assert property (@(posedge clk) now != 24)
  else $error("Fails");

  // Not a failure before the $finish of its own process or action
  always @(posedge clk) begin
    if (now >= 101 && now <= 103) $finish;
    assert property (now != 101)
    else $error("Late");
    assert #0 (now != 102)
    else $error("Late");
    assert final (now != 103)
    else $error("Late");
  end
  assert property (@(posedge clk) now != 104)
  else begin
    $finish;
    $error("Late");
  end
  assert property (@(posedge clk) now != 105)
  else begin : named_finish
    $finish;
    $error("Late");
  end
  initial begin
    wait (now == 106);
    $finish;
    $error("Late");
  end
  // Not an error
  assert property (@(posedge clk) now != 107)
  else $display("Late");
  always @(posedge clk) begin
    if (now == 109) begin
      $finish;
      assert (0)
      else $error("Late");
    end
    if (now == 110) begin
      $finish;
      late();
    end
  end
  task late;
    $error("Late");
  endtask
  // Not in the time step of the $finish
  assert property (@(negedge clk) !(cyc == 4 && kind == 108))
  else $error("Later");
  initial begin
    repeat (20) @(posedge clk);
    $error("Later");
  end
  // Runs again in the time step, so its first report is flushed (IEEE 1800-2023 16.4.2)
  bit again = 0;
  always @(posedge clk) if (now == 111) again <= 1;
  always @(posedge clk, posedge again) begin
    assert #0 (now != 111 || again)
    else $error("Later");
    assert final (now != 111 || again)
    else $error("Later");
  end

  always @(posedge clk) if (ending && last) $finish;

  final $write("*-* All Finished *-*\n");
endmodule
