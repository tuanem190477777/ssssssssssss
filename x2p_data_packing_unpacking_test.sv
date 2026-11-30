`ifndef X2P_DATA_PACKING_UNPACKING_TEST_SV
`define X2P_DATA_PACKING_UNPACKING_TEST_SV

class x2p_data_packing_unpacking_test extends x2p_directed_test_base;
  `uvm_component_utils(x2p_data_packing_unpacking_test)

  function new(string name = "x2p_data_packing_unpacking_test", uvm_component parent = null);
    super.new(name, parent);
    expected_axi = 2;
    expected_apb = 4;
  endfunction

  virtual task run_sequence();
    x2p_data_packing_unpacking_seq seq;
    seq = x2p_data_packing_unpacking_seq::type_id::create("seq");
    seq.start(env.axi_env.axi_system_env.master[0].sequencer);
  endtask
endclass

`endif
