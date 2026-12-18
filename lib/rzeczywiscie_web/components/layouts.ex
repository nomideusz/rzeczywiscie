defmodule RzeczywiscieWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use RzeczywiscieWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @nav [
    {"Properties", "/real-estate"},
    {"Deals", "/deals"},
    {"Favorites", "/favorites"},
    {"Stats", "/stats"}
  ]

  @doc """
  The page frame: logo, the four pages, content, footer.

      <Layouts.app flash={@flash} current_path={@current_path}>
        ...
      </Layouts.app>
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://hexdocs.pm/phoenix/scopes.html)"

  attr :current_path, :string, default: nil, doc: "the current request path, marks the active page"

  slot :inner_block, required: true

  def app(assigns) do
    assigns = assign(assigns, :nav, @nav)

    ~H"""
    <header class="k-head">
      <div class="k-brandbox">
        <.link href={~p"/real-estate"} class="k-brand" aria-label="Kruk, home">
          <.raven /><span>Kruk</span>
        </.link>
      </div>
      <nav class="k-nav" aria-label="Main">
        <.link :for={{label, path} <- @nav} href={path} aria-current={@current_path == path && "page"}>
          {label}
        </.link>
      </nav>
    </header>

    <main>
      {render_slot(@inner_block)}
    </main>

    <footer class="k-foot">
      <span>Listings from OLX and Otodom</span>
      <.link href={~p"/admin"}>Admin</.link>
    </footer>

    <.flash_group flash={@flash} />
    """
  end

  defp raven(assigns) do
    ~H"""
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="116 133 1170 816" fill="currentColor" aria-hidden="true"><path fill-rule="evenodd" d="M 941 135 C 923 137, 896 142, 891 144 C 889 146, 883 148, 879 150 C 874 151, 869 153, 867 155 C 865 156, 861 158, 858 159 C 855 160, 850 163, 847 165 C 844 167, 840 169, 838 170 C 829 175, 808 193, 799 204 C 790 216, 782 226, 779 231 C 778 233, 776 238, 774 240 C 769 248, 762 259, 758 266 C 747 288, 736 307, 733 312 C 731 315, 730 317, 730 317 C 730 318, 726 325, 711 346 C 698 365, 662 402, 626 435 C 595 463, 573 484, 559 498 C 550 506, 538 518, 531 525 C 523 531, 511 542, 504 549 C 497 556, 482 570, 472 580 C 461 590, 445 605, 435 614 C 396 650, 383 662, 320 724 C 311 732, 301 742, 297 745 C 294 749, 277 764, 261 779 C 245 794, 220 817, 207 829 C 194 842, 174 860, 163 871 C 152 882, 137 895, 131 901 C 118 915, 116 919, 125 922 C 130 924, 171 921, 180 917 C 183 916, 191 914, 197 912 C 203 910, 211 908, 215 906 C 219 905, 225 902, 230 902 C 234 901, 241 898, 245 896 C 249 895, 257 892, 261 891 C 265 890, 272 888, 276 886 C 279 884, 286 882, 291 881 C 295 880, 301 878, 304 877 C 306 875, 313 873, 318 871 C 323 870, 330 868, 334 866 C 338 864, 345 862, 349 861 C 354 860, 360 858, 363 856 C 366 855, 373 853, 378 851 C 384 850, 392 847, 396 846 C 400 844, 407 842, 411 841 C 415 840, 421 838, 424 836 C 427 835, 433 832, 437 831 C 442 830, 449 827, 453 826 C 457 824, 464 822, 468 821 C 472 820, 478 818, 481 816 C 484 814, 490 812, 494 811 C 497 811, 505 808, 510 806 C 515 804, 523 802, 527 801 C 531 800, 538 798, 541 796 C 553 791, 582 787, 588 790 C 591 793, 596 801, 599 809 C 601 813, 603 818, 605 821 C 607 823, 609 828, 610 831 C 611 834, 613 840, 616 845 C 618 850, 620 855, 620 856 C 620 857, 622 861, 624 866 C 627 871, 629 877, 630 879 C 631 881, 633 887, 635 891 C 645 911, 641 916, 612 919 C 593 920, 589 921, 582 924 C 580 926, 575 928, 572 929 C 559 933, 555 948, 567 947 C 606 945, 724 945, 747 947 C 758 948, 767 939, 761 934 C 751 925, 724 917, 692 913 C 676 911, 673 909, 671 892 C 670 886, 668 878, 666 873 C 659 853, 659 830, 666 816 C 668 812, 671 805, 672 801 C 675 786, 683 781, 710 778 C 716 778, 718 780, 727 794 C 734 805, 738 811, 752 827 C 758 835, 767 848, 773 857 C 775 862, 779 868, 788 885 C 791 888, 794 893, 795 896 C 804 909, 802 915, 786 918 C 769 922, 761 935, 772 941 C 784 948, 809 949, 897 947 C 933 946, 950 946, 959 947 C 982 949, 984 935, 962 929 C 958 928, 952 926, 948 924 C 942 922, 934 921, 888 915 C 879 914, 867 913, 861 912 C 845 911, 838 905, 831 886 C 830 883, 827 878, 826 876 C 824 873, 822 868, 821 865 C 821 861, 818 855, 816 852 C 814 848, 812 842, 811 838 C 811 835, 809 828, 807 824 C 804 813, 804 800, 807 787 C 808 782, 810 771, 810 764 C 813 745, 817 740, 836 732 C 840 730, 845 727, 847 726 C 848 725, 852 723, 856 721 C 859 720, 864 717, 866 715 C 869 714, 872 711, 874 711 C 876 710, 879 707, 882 705 C 885 703, 890 699, 895 696 C 916 681, 940 657, 952 639 C 954 636, 957 632, 958 631 C 959 630, 962 625, 965 620 C 983 592, 994 571, 999 553 C 1000 549, 1003 540, 1005 533 C 1010 517, 1013 493, 1013 471 C 1013 446, 1015 424, 1017 414 C 1018 409, 1020 400, 1021 393 C 1022 386, 1024 379, 1026 374 C 1028 370, 1030 365, 1031 363 C 1032 359, 1041 346, 1050 333 C 1059 321, 1074 308, 1085 301 C 1088 300, 1092 297, 1094 296 C 1106 287, 1139 284, 1220 284 C 1281 284, 1282 284, 1284 279 C 1286 275, 1284 272, 1275 266 C 1271 263, 1265 258, 1261 256 C 1258 253, 1253 250, 1251 249 C 1249 249, 1246 247, 1245 246 C 1241 243, 1216 231, 1212 229 C 1211 229, 1206 227, 1202 225 C 1198 223, 1192 221, 1189 220 C 1187 219, 1181 217, 1178 215 C 1174 213, 1168 211, 1163 210 C 1158 209, 1151 207, 1148 205 C 1144 203, 1136 201, 1131 200 C 1125 199, 1118 197, 1114 195 C 1110 194, 1104 192, 1101 191 C 1094 190, 1090 188, 1082 182 C 1061 166, 1056 162, 1052 160 C 1050 159, 1046 157, 1044 155 C 1042 153, 1037 151, 1033 149 C 1029 148, 1024 146, 1023 145 C 1011 138, 965 133, 941 135"/></svg>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={show(".phx-client-error #client-error") |> JS.remove_attribute("hidden")}
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-4 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={show(".phx-server-error #server-error") |> JS.remove_attribute("hidden")}
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-4 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

end
