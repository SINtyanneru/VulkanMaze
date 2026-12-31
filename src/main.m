#define VK_USE_PLATFORM_XLIB_KHR

#import <stdint.h>
#import <stdlib.h>
#import <stdio.h>
#import <vulkan/vulkan.h>
#import <X11/Xlib.h>

static Display *display;
static Window window;
static uint32_t window_width;
static uint32_t window_height;

static VkInstance instance;
static VkSurfaceKHR surface;

static VkPhysicalDevice gpu;
static uint32_t queue_family_index;

static VkDevice lgpu;
static VkQueue queue;

static VkSwapchainKHR swapchain;
static VkFormat swapchain_format;
static VkExtent2D swapchain_extent;
static VkImage *image_list;
static VkImageView *image_view_list;
static uint32_t image_count;

static VkCommandPool command_pool;
static VkCommandBuffer command_buffer;
static VkSemaphore image_available_semaphore;
static VkSemaphore render_finished_semaphore;
static VkFence in_flight_fence;

//Xorgのウィンドウを作る
void create_xorg_window(void) {
	//Xサーバーに繋いでいると思われる
	display = XOpenDisplay(NULL);
	if (display == NULL) {
		printf("[FAILED] X鯖に接続できなかった\n");
		exit(1);
	}

	//ウィンドウ作成
	int32_t screen = DefaultScreen(display);
	window_width = 960;
	window_height = 540;
	window = XCreateSimpleWindow(display, RootWindow(display, screen), 0, 0, window_width, window_height, 0, BlackPixel(display, screen), BlackPixel(display, screen));

	//ウィンドウ名(どうも必ずDisplayは必須らしい、なぜかは知らん)
	XStoreName(display, window, "Vulkan迷路");

	//閉じるボタン
	Atom wm_window_close = XInternAtom(display, "WM_DELETE_WINDOW", False);
	XSetWMProtocols(display, window, &wm_window_close, 1);

	//ウィンドウサイズ可変
	XSelectInput(display, window, StructureNotifyMask);
	XMapWindow(display, window);
	XFlush(display);

	printf("[  OK  ] Xorg ウィンドウ初期化\n");
}

//Vulkan初期化
void vulkan_init(void) {
	const char *extention_list[] = {
		VK_KHR_SURFACE_EXTENSION_NAME,
		VK_KHR_XLIB_SURFACE_EXTENSION_NAME
	};

	VkApplicationInfo app_info = {0};
	app_info.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
	app_info.pApplicationName = "maze";
	app_info.apiVersion = VK_API_VERSION_1_3;

	VkInstanceCreateInfo create_info = {0};
	create_info.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
	create_info.pApplicationInfo = &app_info;
	create_info.enabledExtensionCount = 2;
	create_info.ppEnabledExtensionNames = extention_list;

	int result = vkCreateInstance(&create_info, NULL, &instance);
	if (result != VK_SUCCESS) {
		printf("[FAILED] vkCreateInstance(Vulkanｲﾝｽﾀﾝｽ作成): %d\n", result);
		exit(1);
	}

	printf("[  OK  ] Vulkan初期化\n");
}

//Vulkanのサーフェスとやらを作る
//サーフェスはXorgのウィンドウをVulkanから見るためのものらしい
void vulkan_surface_create(void) {
	VkXlibSurfaceCreateInfoKHR create_info = {0};
	create_info.sType = VK_STRUCTURE_TYPE_XLIB_SURFACE_CREATE_INFO_KHR;
	create_info.dpy = display;
	create_info.window = window;

	int result = vkCreateXlibSurfaceKHR(instance, &create_info, NULL, &surface);
	if (result != VK_SUCCESS) {
		printf("[FAILED] vkCreateXlibSurfaceKHR(Vulaknｻｰﾌｪｽ作成): %d\n", result);
		exit(1);
	}

	printf("[  OK  ] Vulkanのｻｰﾌｪｽ作成\n");
}

//物理デバイス(GPU)を選んでくる」
void gpu_pick(void) {
	//デバイスの個数を取得(uint32個ないだろ！)
	uint32_t device_count = 0;
	vkEnumeratePhysicalDevices(instance, &device_count, NULL);

	//デバイスの一覧を取得
	VkPhysicalDevice *device_list = malloc(sizeof(VkPhysicalDevice) * device_count);
	vkEnumeratePhysicalDevices(instance, &device_count, device_list);

	//デバイスを選ぶ(このよくわからないコードで物理GPUを優先的に見つけてくるらしい)
	for (uint32_t i = 0; i < device_count; i++) {
		uint32_t family_count = 0;
		vkGetPhysicalDeviceQueueFamilyProperties(device_list[i], &family_count, NULL);

		VkQueueFamilyProperties *family_list = malloc(sizeof(VkQueueFamilyProperties) * family_count);
		vkGetPhysicalDeviceQueueFamilyProperties(device_list[i], &family_count, family_list);

		for (uint32_t j = 0; j < family_count; j++) {
			VkBool32 present_support = VK_FALSE;
			vkGetPhysicalDeviceSurfaceSupportKHR(device_list[i], j, surface, &present_support);

			if ((family_list[j].queueFlags & VK_QUEUE_GRAPHICS_BIT) && present_support) {
				gpu = device_list[i];
				queue_family_index = j;
				free(family_list);
				free(device_list);

				printf("[  OK  ] GPUを見つけました\n");
				return;
			}
		}
		free(family_list);
	}

	printf("[FAILED] GPUを見つけれなかった");
	exit(1);
}

//選んだGPUから論理デバイスを作る
void lgpu_create(void) {
	float priority = 1.0F;

	//論理デバイスのキュー？
	VkDeviceQueueCreateInfo queue_info = {0};
	queue_info.sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO;
	queue_info.queueFamilyIndex = queue_family_index;
	queue_info.queueCount = 1;
	queue_info.pQueuePriorities = &priority;

	const char *extention_list[] = {
		VK_KHR_SWAPCHAIN_EXTENSION_NAME,
	};

	//呪文
	VkPhysicalDeviceVulkan13Features feature13 = {0};
	feature13.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES;
	feature13.dynamicRendering = VK_TRUE;

	//論理デバイス本体？
	VkDeviceCreateInfo create_info = {0};
	create_info.sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO;
	create_info.pNext = &feature13;
	create_info.queueCreateInfoCount = 1;
	create_info.pQueueCreateInfos = &queue_info;
	create_info.enabledExtensionCount = 1;
	create_info.ppEnabledExtensionNames = extention_list;

	//論理デバイス作成
	VkResult result = vkCreateDevice(gpu, &create_info, NULL, &lgpu);
	if (result != VK_SUCCESS) {
		printf("[FAILED] vkCreateDevice(論理ﾃﾞﾊﾞｲｽ作成): %d\n", result);
		exit(1);
	}

	vkGetDeviceQueue(lgpu, queue_family_index, 0, &queue);
	printf("[  OK  ] 論理デバイスを作成\n");
}

//スワップチェーンを作る
//表示用の画像を複数枚持って、それをローテーションする技術
void swapchain_create(void) {
	//どんぐらい持てるかを聞いているはず
	VkSurfaceCapabilitiesKHR capability;
	vkGetPhysicalDeviceSurfaceCapabilitiesKHR(gpu, surface, &capability);

	//画像のフォーマットを取得しているはず
	uint32_t format_count = 0;
	vkGetPhysicalDeviceSurfaceFormatsKHR(gpu, surface, &format_count, NULL);
	VkSurfaceFormatKHR *format_list = malloc(sizeof(VkSurfaceFormatKHR) * format_count);
	vkGetPhysicalDeviceSurfaceFormatsKHR(gpu, surface, &format_count, format_list);

	//画像のフォーマットを選んでいるはず
	VkSurfaceFormatKHR chose_format = format_list[0];
	for (uint32_t i = 0; i < format_count; i++) {
		if (format_list[i].format == VK_FORMAT_B8G8R8A8_SRGB && format_list[i].colorSpace == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR) {
			chose_format = format_list[i];
			break;
		}
	}
	free(format_list);

	//グローバル変数にセット
	swapchain_extent.width = window_width;
	swapchain_extent.height = window_height;
	if (capability.currentExtent.width != 0xFFFFFFFF) {
		swapchain_extent = capability.currentExtent;
	}
	swapchain_format = chose_format.format;

	//なにこれ
	uint32_t count = capability.minImageCount + 1;
	if (capability.maxImageCount > 0 && count > capability.maxImageCount) {
		count = capability.maxImageCount;
	}

	//スワップチェーンを作っているはず
	VkSwapchainCreateInfoKHR create_info = {0};
	create_info.sType = VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR;
	create_info.surface = surface;
	create_info.minImageCount = count;
	create_info.imageFormat = chose_format.format;
	create_info.imageColorSpace = chose_format.colorSpace;
	create_info.imageExtent = swapchain_extent;
	create_info.imageArrayLayers = 1;
	create_info.imageUsage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
	create_info.imageSharingMode = VK_SHARING_MODE_EXCLUSIVE;
	create_info.preTransform = capability.currentTransform;
	create_info.compositeAlpha = VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;
	create_info.presentMode = VK_PRESENT_MODE_FIFO_KHR;
	create_info.clipped = VK_TRUE;

	VkResult result = vkCreateSwapchainKHR(lgpu, &create_info, NULL, &swapchain);
	if (result != VK_SUCCESS) {
		printf("[FAILED] vkCreateSwapchainKHR(ｽﾜｯﾌﾟﾁｪｰﾝ作成): %d\n", result);
		exit(1);
	}

	//なんだこれは
	vkGetSwapchainImagesKHR(lgpu, swapchain, &image_count, NULL);
	image_list = malloc(sizeof(VkImage) * image_count);
	vkGetSwapchainImagesKHR(lgpu, swapchain, &image_count, image_list);

	image_view_list = malloc(sizeof(VkImageView) * image_count);
	for (uint32_t i = 0; i < image_count; i++) {
		VkImageViewCreateInfo view_info = {0};
		view_info.sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO;
		view_info.image = image_list[i];
		view_info.viewType = VK_IMAGE_VIEW_TYPE_2D;
		view_info.format = swapchain_format;
		view_info.subresourceRange.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
		view_info.subresourceRange.levelCount = 1;
		view_info.subresourceRange.layerCount = 1;
		vkCreateImageView(lgpu, &view_info, NULL, &image_view_list[i]);
	}

	printf("[  OK  ] ｽﾜｯﾌﾟﾁｪｰﾝ作成OK %d枚の画像が有ります\n", image_count);
}

void command_and_sync_create(void) {
	//コマンドプールを作る
	VkCommandPoolCreateInfo pool_info = {0};
	pool_info.sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO;
	pool_info.flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
	pool_info.queueFamilyIndex = queue_family_index;
	vkCreateCommandPool(lgpu, &pool_info, NULL, &command_pool);

	//コマンドバッファを確保する
	VkCommandBufferAllocateInfo alloc_info = {0};
	alloc_info.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO;
	alloc_info.commandPool = command_pool;
	alloc_info.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
	alloc_info.commandBufferCount = 1;
	vkAllocateCommandBuffers(lgpu, &alloc_info, &command_buffer);

	//なんだこれ
	VkSemaphoreCreateInfo semaphore_info = {0};
	semaphore_info.sType = VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO;
	vkCreateSemaphore(lgpu, &semaphore_info, NULL, &image_available_semaphore);
	vkCreateSemaphore(lgpu, &semaphore_info, NULL, &render_finished_semaphore);

	//なんだこれ
	VkFenceCreateInfo fence_info = {0};
	fence_info.sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO;
	fence_info.flags = VK_FENCE_CREATE_SIGNALED_BIT;
	vkCreateFence(lgpu, &fence_info, NULL, &in_flight_fence);

	printf("[  OK  ] ｺﾏﾝﾄﾞと同期を初期化\n");
}

void recreate_swapchain() {
	vkDeviceWaitIdle(lgpu);

	for (uint32_t i = 0; i < image_count; i++) {
		vkDestroyImageView(lgpu, image_view_list[i], NULL);
	}
	free(image_view_list);
	free(image_list);
	vkDestroySwapchainKHR(lgpu, swapchain, NULL);

	swapchain_create();
}

//描画ループ
void draw(void) {
	vkWaitForFences(lgpu, 1, &in_flight_fence, VK_TRUE, UINT64_MAX);

	uint32_t image_index = 0;
	VkResult result = vkAcquireNextImageKHR(lgpu, swapchain, UINT64_MAX,
		image_available_semaphore, VK_NULL_HANDLE, &image_index);
	if (result == VK_ERROR_OUT_OF_DATE_KHR) {
		return;
	}

	vkResetFences(lgpu, 1, &in_flight_fence);
	vkResetCommandBuffer(command_buffer, 0);

	VkCommandBufferBeginInfo begin_info = {0};
	begin_info.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
	vkBeginCommandBuffer(command_buffer, &begin_info);

	VkImageMemoryBarrier barrier = {0};
	barrier.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER;
	barrier.oldLayout = VK_IMAGE_LAYOUT_UNDEFINED;
	barrier.newLayout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
	barrier.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
	barrier.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
	barrier.image = image_list[image_index];
	barrier.subresourceRange.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
	barrier.subresourceRange.levelCount = 1;
	barrier.subresourceRange.layerCount = 1;
	barrier.srcAccessMask = 0;
	barrier.dstAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;
	vkCmdPipelineBarrier(command_buffer,
		VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
		VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
		0, 0, NULL, 0, NULL, 1, &barrier);

	VkRenderingAttachmentInfo attachment = {0};
	attachment.sType = VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO;
	attachment.imageView = image_view_list[image_index];
	attachment.imageLayout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
	attachment.loadOp = VK_ATTACHMENT_LOAD_OP_CLEAR;
	attachment.storeOp = VK_ATTACHMENT_STORE_OP_STORE;
	attachment.clearValue.color = (VkClearColorValue){{0.0F, 0.0F, 1.0F, 1.0F}};

	VkRenderingInfo rendering_info = {0};
	rendering_info.sType = VK_STRUCTURE_TYPE_RENDERING_INFO;
	rendering_info.renderArea.extent = swapchain_extent;
	rendering_info.layerCount = 1;
	rendering_info.colorAttachmentCount = 1;
	rendering_info.pColorAttachments = &attachment;

	vkCmdBeginRendering(command_buffer, &rendering_info);
	vkCmdEndRendering(command_buffer);

	barrier.oldLayout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
	barrier.newLayout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;
	barrier.srcAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;
	barrier.dstAccessMask = 0;
	vkCmdPipelineBarrier(command_buffer,
		VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
		VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,
		0, 0, NULL, 0, NULL, 1, &barrier);

	vkEndCommandBuffer(command_buffer);

	VkPipelineStageFlags wait_stage = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
	VkSubmitInfo submit_info = {0};
	submit_info.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO;
	submit_info.waitSemaphoreCount = 1;
	submit_info.pWaitSemaphores = &image_available_semaphore;
	submit_info.pWaitDstStageMask = &wait_stage;
	submit_info.commandBufferCount = 1;
	submit_info.pCommandBuffers = &command_buffer;
	submit_info.signalSemaphoreCount = 1;
	submit_info.pSignalSemaphores = &render_finished_semaphore;
	vkQueueSubmit(queue, 1, &submit_info, in_flight_fence);

	VkPresentInfoKHR present_info = {0};
	present_info.sType = VK_STRUCTURE_TYPE_PRESENT_INFO_KHR;
	present_info.waitSemaphoreCount = 1;
	present_info.pWaitSemaphores = &render_finished_semaphore;
	present_info.swapchainCount = 1;
	present_info.pSwapchains = &swapchain;
	present_info.pImageIndices = &image_index;
	vkQueuePresentKHR(queue, &present_info);
}

int main(void) {
	create_xorg_window();

	vulkan_init();
	vulkan_surface_create();

	gpu_pick();
	lgpu_create();

	swapchain_create();
	command_and_sync_create();

	int running = 1;
	Atom wm_delete = XInternAtom(display, "WM_DELETE_WINDOW", False);
	XSetWMProtocols(display, window, &wm_delete, 1);
	XSelectInput(display, window, ExposureMask | StructureNotifyMask | KeyPressMask);

	while (running) {
		while (XPending(display) > 0) {
			XEvent event;
			XNextEvent(display, &event);

			if (event.type == ClientMessage && (Atom)event.xclient.data.l[0] == wm_delete) {
				running = 0;
			}

			//リサイズ
			if (event.type == ConfigureNotify) {
				window_width = event.xconfigure.width;
				window_height = event.xconfigure.height;
				recreate_swapchain();
			}
		}
		draw();
	}
	vkDeviceWaitIdle(lgpu);

	return 0;
}