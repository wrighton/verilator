// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define STRINGIFY(x) `"x`"
// verilog_format: on

// A call has its effect even if its result is overwritten before it is read
module t;
  string name = {`STRINGIFY(`TEST_OBJ_DIR), "/data.txt"};
  int fd;
  int result;

  // Number of characters in a file
  function automatic int size(string path);
    automatic int file = $fopen(path, "r");
    automatic int unused = $fseek(file, 0, 2);
    size = $ftell(file);
    $fclose(file);
  endfunction
  function automatic int nextChar();
    return $fgetc(fd);
  endfunction

  initial begin
    fd = $fopen(name, "w");
    $fwrite(fd, "0123456789");
    $fclose(fd);
    fd = $fopen(name, "r");

    // $fgetc
    result = $fgetc(fd);
    result = $fgetc(fd);
    `checkd(result, "1");
    repeat (3) result = $fgetc(fd) + 1;
    `checkd(result, "5");
    result = $fgetc(fd);
    if (size(name) == 10) result = 1;
    else result = 2;
    `checkd(result, 1);
    repeat (2) result = nextChar();
    `checkd(result, "7");
    result = $fseek(fd, 5, 0);

    // $ungetc
    result = $ungetc("x", fd);
    result = 0;
    `checkd($fgetc(fd), "x");
    `checkd($fgetc(fd), "5");

    // An overwritten value without an effect is not needed
    result = 5;
    result = $fgetc(fd);
    `checkd(result, "6");
    result = 6;
    if (size(name) == 10) result = $fgetc(fd);
    else result = $fgetc(fd) + 1;
    `checkd(result, "7");

    // $fseek
    result = $fseek(fd, 2, 0);
    result = $fseek(fd, 5, 1);
    `checkd($ftell(fd), 7);
    $fclose(fd);

    // $system
    result = $system({"printf ab >> ", name});
    result = $system({"printf cd >> ", name});
    `checkd(size(name), 14);

    // $fopen, which empties the file
    result = $fopen(name, "w");
    result = $fopen({name, "2"}, "w");
    `checkd(size(name), 0);

    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end

  // An overwritten $urandom still advances the random sequence
  class Drawer;
    int value;
    function void draw();
      value = $urandom;
    endfunction
    function void drawTwice();
      value = $urandom;
      value = $urandom;
    endfunction
  endclass
  initial begin
    automatic Drawer drawer = new;
    automatic int first;
    automatic int second;
    process::self().srandom(5);
    drawer.draw();
    first = drawer.value;
    drawer.draw();
    second = drawer.value;
    `checkd(first == second, 0);
    process::self().srandom(5);
    drawer.drawTwice();
    `checkd(drawer.value, second);
  end
endmodule
